import Foundation
import CoreBluetooth
import UIKit
import EventKit

/// Motor BLE Dual-Role (Central + Peripheral Server) para conexión instantánea y permanente
/// entre iOS y el reloj Wear OS sin nombres ni identificadores hardcodeados:
///  • Rol 1 (CBPeripheralManager): Publica `BridgeSyncService` en la tabla GATT del propio iPhone.
///    Como el reloj ya está conectado al iPhone para leer ANCS/AMS, descubre este servicio sobre
///    su conexión existente (`activeGatt`) en < 1 segundo y además entrega su `CBPeer.identifier`
///    exacto para que `CBCentralManager` se enlace en sentido inverso de forma determinística.
///  • Rol 2 (CBCentralManager): Escanea, recupera por UUID y mantiene el enlace con el servidor GATT del reloj.
@MainActor
final class WatchBleCentralManager: NSObject, ObservableObject {
    static let shared = WatchBleCentralManager()

    // MARK: - Estado Publicado
    @Published private(set) var linkState: WatchLinkState = .searching
    @Published private(set) var watchName: String = "Reloj Wear OS"
    @Published private(set) var telemetry = WatchTelemetryPayload()
    @Published private(set) var lastTelemetryDate: Date?
    @Published private(set) var isSyncing = false
    @Published private(set) var isRingingWatch = false
    @Published private(set) var recentNotifications: [WatchNotificationLogItem] = []
    @Published private(set) var blockedBundles: Set<String> = []
    @Published private(set) var priorityBundles: Set<String> = []
    @Published private(set) var discoveredApps: [IosAppFilterCatalogItem] = IosAppFilterCatalogItem.defaultCatalog
    @Published private(set) var notificationMode: WatchNotificationMode = .normal
    @Published private(set) var watchSettings = WatchDeviceSettings()

    var isConnected: Bool { linkState.isReady }

    // MARK: - Central Role Internals
    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var telemetryChar: CBCharacteristic?
    private var commandChar: CBCharacteristic?
    private var eventChar: CBCharacteristic?
    private var notifModeChar: CBCharacteristic?

    // MARK: - Peripheral Server Role Internals (Fast-Link sobre activeGatt del reloj)
    private var peripheralManager: CBPeripheralManager!
    private var localCommandChar: CBMutableCharacteristic?
    private var localTelemetryChar: CBMutableCharacteristic?
    private var localEventChar: CBMutableCharacteristic?
    private var localNotifModeChar: CBMutableCharacteristic?
    private var isLocalServicePublished = false
    private var hasSubscribedWatchCentral = false
    private var pendingPeripheralUpdates: [Data] = []

    private var retryTask: Task<Void, Never>?
    private var nameScanTask: Task<Void, Never>?
    private var ringWatchTimeoutTask: Task<Void, Never>?
    private var calendarFetchTask: Task<Void, Never>?
    private var serviceRetryCount = 0
    private var lastContextSent: Date = .distantPast
    private var lastCalendarFetch: Date = .distantPast
    private var cachedNextCalendarEvent: String?

    private let defaults = UserDefaults.standard
    private let eventStore = EKEventStore()
    private static let calendarTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private enum Keys {
        static let blocked = "bridge_blocked_bundles"
        static let priority = "bridge_priority_bundles"
        static let watchId = "bridge_saved_watch_uuid"
        static let watchName = "bridge_saved_watch_name"
        static let resolvedApps = "bridge_resolved_app_names"
    }

    private override init() {
        super.init()
        UIDevice.current.isBatteryMonitoringEnabled = true
        blockedBundles = Set(defaults.stringArray(forKey: Keys.blocked) ?? ["com.apple.tips"])
        let defaultPriority = ["com.apple.mobilephone", "net.whatsapp.WhatsApp", "com.apple.MobileSMS"]
        priorityBundles = Set(defaults.stringArray(forKey: Keys.priority) ?? defaultPriority)
        watchSettings.dailyStepGoal = HealthKitSyncManager.shared.dailyStepGoal
        if let saved = defaults.string(forKey: Keys.watchName), !saved.isEmpty {
            watchName = saved
        }
        loadSavedAppNames()

        central = CBCentralManager(
            delegate: self,
            queue: nil,
            options: [
                CBCentralManagerOptionRestoreIdentifierKey: "com.ancsbridge.ios.central",
                CBCentralManagerOptionShowPowerAlertKey: true
            ]
        )

        peripheralManager = CBPeripheralManager(
            delegate: self,
            queue: nil,
            options: [
                CBPeripheralManagerOptionRestoreIdentifierKey: "com.ancsbridge.ios.peripheral"
            ]
        )

        HealthKitSyncManager.shared.onBodyCompositionChanged = { [weak self] comp in
            self?.sendBodyComposition(comp)
        }

        NotificationCenter.default.addObserver(
            forName: UIDevice.batteryLevelDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.sendPhoneContext() }
        }
        NotificationCenter.default.addObserver(
            forName: UIDevice.batteryStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.sendPhoneContext() }
        }
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshCalendarCacheInBackground(force: true)
            }
        }
    }

    // MARK: - Conexión y Descubrimiento

    func reconnect() {
        setupLocalPeripheralServiceIfNeeded()

        switch central.state {
        case .poweredOn: break
        case .unauthorized:
            linkState = .unauthorized
            return
        case .poweredOff:
            linkState = .bluetoothOff
            return
        default:
            return
        }

        if linkState == .ready && (peripheral?.state == .connected || hasSubscribedWatchCentral) {
            requestSyncNow()
            return
        }

        // 1. Reloj guardado por UUID
        if let idString = defaults.string(forKey: Keys.watchId),
           let uuid = UUID(uuidString: idString),
           let known = central.retrievePeripherals(withIdentifiers: [uuid]).first {
            connect(known)
        }

        // 2. Periféricos ya conectados al sistema iOS
        let systemConnected = central.retrieveConnectedPeripherals(withServices: [
            BridgeBleUUIDs.bridgeService,
            BridgeBleUUIDs.genericHeartRateService
        ])
        if let linked = systemConnected.first(where: { isLikelyWatch($0) }) ?? systemConnected.first {
            connect(linked)
        }

        // 3. Escaneo activo
        startScanning()
    }

    private func startScanning() {
        guard central.state == .poweredOn else { return }
        if !linkState.isReady && linkState != .connecting && linkState != .discovering {
            linkState = .searching
        }
        central.stopScan()
        central.scanForPeripherals(
            withServices: [BridgeBleUUIDs.bridgeService, BridgeBleUUIDs.genericHeartRateService],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )

        nameScanTask?.cancel()
        nameScanTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard let self, !Task.isCancelled, !self.linkState.isReady,
                  UIApplication.shared.applicationState == .active,
                  self.central.state == .poweredOn else { return }
            self.central.stopScan()
            self.central.scanForPeripherals(withServices: nil, options: nil)
        }
    }

    private func bindCentralPeerIfNeeded(_ peerId: UUID) {
        defaults.set(peerId.uuidString, forKey: Keys.watchId)
        guard central.state == .poweredOn else { return }
        if peripheral?.identifier == peerId && (peripheral?.state == .connected || peripheral?.state == .connecting) {
            return
        }
        if let matched = central.retrievePeripherals(withIdentifiers: [peerId]).first {
            connect(matched)
        }
    }

    private func connect(_ p: CBPeripheral) {
        if let current = peripheral, current.identifier != p.identifier, current.state != .disconnected {
            central.cancelPeripheralConnection(current)
        }
        peripheral = p
        p.delegate = self
        if let name = p.name, !name.isEmpty { updateWatchName(name) }

        switch p.state {
        case .connected:
            if !linkState.isReady { linkState = .discovering }
            discoverBridgeService(on: p)
        case .connecting:
            if !linkState.isReady { linkState = .connecting }
        default:
            if !linkState.isReady { linkState = .connecting }
            central.connect(p, options: [
                CBConnectPeripheralOptionNotifyOnConnectionKey: true,
                CBConnectPeripheralOptionNotifyOnDisconnectionKey: true
            ])
        }
    }

    private func discoverBridgeService(on p: CBPeripheral) {
        p.discoverServices([BridgeBleUUIDs.bridgeService])
    }

    private func isLikelyWatch(_ p: CBPeripheral) -> Bool {
        let name = (p.name ?? "").lowercased()
        return name.contains("watch") || name.contains("galaxy") || name.contains("wear") || name.hasPrefix("sm-")
    }

    private func resetCharacteristics() {
        telemetryChar = nil
        commandChar = nil
        eventChar = nil
        notifModeChar = nil
    }

    private func scheduleRetry(after seconds: Double, _ block: @escaping @MainActor () -> Void) {
        retryTask?.cancel()
        retryTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            block()
        }
    }

    private func updateWatchName(_ raw: String) {
        guard let normalized = DeviceHardwareResolver.normalizeWatchName(raw) else { return }
        watchName = normalized
        defaults.set(normalized, forKey: Keys.watchName)
    }

    private func loadSavedAppNames() {
        guard let dict = defaults.dictionary(forKey: Keys.resolvedApps) as? [String: String] else { return }
        for (bundleId, appName) in dict {
            upsertDiscoveredApp(bundleId: bundleId, appName: appName)
        }
    }

    private func upsertDiscoveredApp(bundleId: String, appName: String) {
        guard !bundleId.isEmpty, !appName.isEmpty else { return }
        if let idx = discoveredApps.firstIndex(where: { $0.bundleId == bundleId }) {
            discoveredApps[idx].name = appName
        } else {
            discoveredApps.append(
                IosAppFilterCatalogItem(name: appName, bundleId: bundleId, symbol: "app.badge.fill")
            )
        }
        var saved = (defaults.dictionary(forKey: Keys.resolvedApps) as? [String: String]) ?? [:]
        saved[bundleId] = appName
        defaults.set(saved, forKey: Keys.resolvedApps)
    }

    // MARK: - Servidor GATT Local en iOS (CBPeripheralManager)

    private func setupLocalPeripheralServiceIfNeeded() {
        guard peripheralManager.state == .poweredOn else { return }
        if !isLocalServicePublished {
            let telChar = CBMutableCharacteristic(
                type: BridgeBleUUIDs.telemetryChar,
                properties: [.read, .write, .writeWithoutResponse, .notify],
                value: nil,
                permissions: [.readable, .writeable]
            )
            let cmdChar = CBMutableCharacteristic(
                type: BridgeBleUUIDs.commandConfigChar,
                properties: [.read, .write, .writeWithoutResponse, .notify],
                value: nil,
                permissions: [.readable, .writeable]
            )
            let evtChar = CBMutableCharacteristic(
                type: BridgeBleUUIDs.watchEventChar,
                properties: [.read, .write, .writeWithoutResponse, .notify],
                value: nil,
                permissions: [.readable, .writeable]
            )
            let modeChar = CBMutableCharacteristic(
                type: BridgeBleUUIDs.notifModeChar,
                properties: [.read, .write, .writeWithoutResponse, .notify],
                value: nil,
                permissions: [.readable, .writeable]
            )

            let service = CBMutableService(type: BridgeBleUUIDs.bridgeService, primary: true)
            service.characteristics = [telChar, cmdChar, evtChar, modeChar]

            localTelemetryChar = telChar
            localCommandChar = cmdChar
            localEventChar = evtChar
            localNotifModeChar = modeChar

            peripheralManager.removeAllServices()
            peripheralManager.add(service)
        } else if !peripheralManager.isAdvertising {
            peripheralManager.startAdvertising([
                CBAdvertisementDataServiceUUIDsKey: [BridgeBleUUIDs.bridgeService],
                CBAdvertisementDataLocalNameKey: "WatchBridgeIOS"
            ])
        }
    }

    private func buildCombinedPhoneContextPayload() -> [String: Any] {
        let level = UIDevice.current.batteryLevel
        let state = UIDevice.current.batteryState
        let machineCode = DeviceHardwareResolver.currentMachineIdentifier()

        var payload: [String: Any] = [
            "cmd": "PHONE_CONTEXT",
            "chg": state == .charging || state == .full,
            "platform": "iOS",
            "phoneName": String(UIDevice.current.name.prefix(28)),
            "phoneModel": machineCode
        ]
        if level >= 0 {
            payload["bat"] = Int((level * 100).rounded())
        }
        refreshCalendarCacheInBackground(force: false)
        if let next = cachedNextCalendarEvent {
            payload["nextEvent"] = String(next.prefix(40))
        }
        let comp = HealthKitSyncManager.shared.bodyComposition
        if let wt = comp.weightKg { payload["wt"] = (wt * 10).rounded() / 10 }
        if let fat = comp.bodyFatPercent { payload["fat"] = (fat * 10).rounded() / 10 }
        if let bmi = comp.bmi { payload["bmi"] = (bmi * 10).rounded() / 10 }
        if let lean = comp.leanMassKg { payload["lean"] = (lean * 10).rounded() / 10 }
        if let src = comp.sourceName { payload["src"] = String(src.prefix(16)) }
        if let mts = comp.measuredAt { payload["mts"] = Int64(mts.timeIntervalSince1970 * 1000) }
        return payload
    }

    // MARK: - Acciones Públicas desde la UI de iPhone

    func requestSyncNow() {
        isSyncing = true
        sendJson(["cmd": "SYNC_NOW"])
        if let p = peripheral, let c = telemetryChar { p.readValue(for: c) }
        sendPhoneContext()
        Task {
            await HealthKitSyncManager.shared.refreshBodyComposition()
            sendBodyComposition(HealthKitSyncManager.shared.bodyComposition)
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            isSyncing = false
        }
    }

    func toggleFindWatch() {
        if isRingingWatch {
            stopFindingWatch()
        } else {
            findWatch()
        }
    }

    func findWatch() {
        isRingingWatch = true
        sendJson([
            "cmd": "PING_WATCH",
            "active": true
        ])
        ringWatchTimeoutTask?.cancel()
        ringWatchTimeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 18_000_000_000)
            guard let self, !Task.isCancelled else { return }
            self.isRingingWatch = false
        }
    }

    func stopFindingWatch() {
        ringWatchTimeoutTask?.cancel()
        isRingingWatch = false
        sendJson([
            "cmd": "PING_WATCH",
            "active": false
        ])
    }

    func notifyPhoneAlarmStopped() {
        sendJson(["cmd": "FIND_PHONE_STOPPED"])
    }

    func measureWatchHeartRate() {
        sendJson(["cmd": "MEASURE_HR"])
    }

    func clearWatchNotifications() {
        sendJson(["cmd": "CLEAR_NOTIFS"])
    }

    func setWatchMuted(_ muted: Bool) {
        setNotificationMode(muted ? .dnd : .normal)
    }

    func setNotificationMode(_ mode: WatchNotificationMode) {
        notificationMode = mode
        telemetry.dnd = (mode == .dnd)
        telemetry.notifMode = mode.rawValue
        if let p = peripheral, p.state == .connected, let c = notifModeChar {
            let writeType: CBCharacteristicWriteType = c.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
            p.writeValue(mode.payload, for: c, type: writeType)
        }
        sendJson(["v": 2, "cmd": "SET_NOTIF_MODE", "mode": mode.rawValue])
    }

    func cycleNotificationMode() {
        let next: WatchNotificationMode
        switch notificationMode {
        case .normal: next = .mute
        case .mute: next = .dnd
        case .dnd: next = .normal
        }
        setNotificationMode(next)
    }

    func setHapticStrength(_ strength: WatchHapticStrength) {
        watchSettings.hapticStrength = strength
        sendJson(["v": 2, "cmd": "SET_WATCH_PREFS", "hap": strength.rawValue])
    }

    func testWatchHaptic(_ strength: WatchHapticStrength? = nil) {
        let target = strength ?? watchSettings.hapticStrength
        sendJson(["v": 2, "cmd": "TEST_HAPTIC", "hap": target.rawValue])
    }

    func setNotificationPrivacy(_ enabled: Bool) {
        watchSettings.notificationPrivacy = enabled
        sendJson(["v": 2, "cmd": "SET_WATCH_PREFS", "priv": enabled])
    }

    func setAllowSilentIosAlerts(_ enabled: Bool) {
        watchSettings.allowSilentIosAlerts = enabled
        sendJson(["v": 2, "cmd": "SET_WATCH_PREFS", "sil": enabled])
    }

    func setTilePrimaryMetric(_ metric: WatchTilePrimaryMetric) {
        watchSettings.tileMetric = metric
        sendJson(["v": 2, "cmd": "SET_WATCH_PREFS", "tile": metric.rawValue])
    }

    func setDailyStepGoal(_ goal: Int) {
        let clamped = min(50000, max(1000, goal))
        watchSettings.dailyStepGoal = clamped
        HealthKitSyncManager.shared.updateStepGoal(clamped)
        sendJson(["v": 2, "cmd": "SET_WATCH_PREFS", "goal": clamped])
    }

    func setAutoPanEnabled(_ enabled: Bool) {
        watchSettings.autoPanEnabled = enabled
        sendJson(["v": 2, "cmd": "SET_WATCH_PREFS", "pan": enabled])
    }

    func setWatchFlashlight(_ mode: WatchFlashlightMode) {
        watchSettings.flashlightMode = mode
        sendJson(["v": 2, "cmd": "SET_FLASHLIGHT", "mode": mode.rawValue])
    }

    func toggleWatchFlashlight() {
        let next: WatchFlashlightMode = (watchSettings.flashlightMode == .off) ? .white : .off
        setWatchFlashlight(next)
    }

    func syncWatchTimeAndContext() {
        sendPhoneContext()
        sendJson(["v": 2, "cmd": "SYNC_TIME"])
    }

    func openRemoteCameraFromPhone() {
        RemoteCameraController.shared.presentAndStart()
        sendCameraStatus("ready")
    }

    func sendCameraStatus(_ status: String) {
        sendJson(["v": 2, "cmd": "CAMERA_STATUS", "status": status])
    }

    private func applyNotificationModeFromWatch(_ data: Data) {
        guard let mode = WatchNotificationMode.decode(data) else { return }
        notificationMode = mode
        telemetry.dnd = (mode == .dnd)
        telemetry.notifMode = mode.rawValue
    }

    func sendMediaCommand(_ action: String) {
        sendJson(["cmd": "MEDIA_CMD", "action": action])
    }

    func isAllowed(_ bundleId: String) -> Bool { !blockedBundles.contains(bundleId) }

    func setAllowed(_ allowed: Bool, bundleId: String) {
        if allowed { blockedBundles.remove(bundleId) } else { blockedBundles.insert(bundleId) }
        let array = Array(blockedBundles).sorted()
        defaults.set(array, forKey: Keys.blocked)
        sendJson(["cmd": "SET_BLOCKED", "bundles": array])
    }

    func isPriority(_ bundleId: String) -> Bool { priorityBundles.contains(bundleId) }

    func setPriority(_ isPriority: Bool, bundleId: String) {
        if isPriority { priorityBundles.insert(bundleId) } else { priorityBundles.remove(bundleId) }
        let array = Array(priorityBundles).sorted()
        defaults.set(array, forKey: Keys.priority)
        sendJson(["v": 2, "cmd": "SET_PRIORITY", "bundles": array])
    }

    func clearRecentNotifications() {
        recentNotifications.removeAll()
    }

    func sendPhoneContext() {
        let payload = buildCombinedPhoneContextPayload()
        if sendJson(payload) { lastContextSent = Date() }
    }

    func sendBodyComposition(_ comp: BodyComposition) {
        guard !comp.isEmpty else { return }
        sendJson(comp.blePayload())
    }

    @discardableResult
    private func sendJson(_ dict: [String: Any]) -> Bool {
        var payload = dict
        if payload["v"] == nil {
            payload["v"] = 2
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return false }
        var sent = false

        // Vía 1: Escritura como Central hacia el servidor GATT del reloj
        if let p = peripheral, p.state == .connected, let c = commandChar {
            let writeType: CBCharacteristicWriteType = c.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
            p.writeValue(data, for: c, type: writeType)
            sent = true
        }

        // Vía 2: Notificación desde el servidor GATT local de iOS hacia activeGatt del reloj (con cola anti-pérdida)
        if peripheralManager.state == .poweredOn, let localCmd = localCommandChar {
            let ok = peripheralManager.updateValue(data, for: localCmd, onSubscribedCentrals: nil)
            if ok {
                sent = true
            } else {
                if pendingPeripheralUpdates.count >= 16 {
                    pendingPeripheralUpdates.removeFirst()
                }
                pendingPeripheralUpdates.append(data)
                sent = true
            }
        }

        return sent
    }

    private func flushPendingPeripheralUpdates() {
        guard peripheralManager.state == .poweredOn, let localCmd = localCommandChar else { return }
        while let next = pendingPeripheralUpdates.first {
            if peripheralManager.updateValue(next, for: localCmd, onSubscribedCentrals: nil) {
                pendingPeripheralUpdates.removeFirst()
            } else {
                break
            }
        }
    }

    private func refreshCalendarCacheInBackground(force: Bool) {
        let status = EKEventStore.authorizationStatus(for: .event)
        guard status == .fullAccess else {
            cachedNextCalendarEvent = nil
            return
        }
        let now = Date()
        if !force && now.timeIntervalSince(lastCalendarFetch) < 300 {
            return
        }
        if calendarFetchTask != nil { return }
        lastCalendarFetch = now
        calendarFetchTask = Task.detached(priority: .utility) { [weak self] in
            let store = EKEventStore()
            let predicate = store.predicateForEvents(
                withStart: now,
                end: now.addingTimeInterval(12 * 3600),
                calendars: nil
            )
            let nextEvent = store.events(matching: predicate)
                .filter { !$0.isAllDay }
                .sorted { $0.startDate < $1.startDate }
                .first
            let rawSummary: (Date, String)? = nextEvent.map { ($0.startDate, $0.title ?? "") }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.calendarFetchTask = nil
                if let (startDate, title) = rawSummary {
                    self.cachedNextCalendarEvent = "\(Self.calendarTimeFormatter.string(from: startDate)) \(title)"
                } else {
                    self.cachedNextCalendarEvent = nil
                }
            }
        }
    }

    func requestCalendarAccess() {
        guard EKEventStore.authorizationStatus(for: .event) == .notDetermined else { return }
        eventStore.requestFullAccessToEvents { [weak self] granted, _ in
            Task { @MainActor in
                if granted {
                    self?.refreshCalendarCacheInBackground(force: true)
                }
                self?.sendPhoneContext()
            }
        }
    }

    // MARK: - Procesamiento de Datos Entrantes del Reloj

    private func handleTelemetry(_ data: Data) {
        guard let decoded = try? JSONDecoder().decode(WatchTelemetryPayload.self, from: data), decoded.hasData else {
            if let p = peripheral, let c = telemetryChar { p.readValue(for: c) }
            return
        }
        if linkState != .ready {
            onLinkReady()
        }
        if telemetry != decoded {
            telemetry = decoded
        }
        let resolvedMode = decoded.resolvedNotificationMode
        if notificationMode != resolvedMode {
            notificationMode = resolvedMode
        }
        lastTelemetryDate = Date()
        if isSyncing {
            isSyncing = false
        }
        if !decoded.model.isEmpty {
            updateWatchName(decoded.model)
        }
        HealthKitSyncManager.shared.ingestWatchTelemetry(decoded)

        if Date().timeIntervalSince(lastContextSent) > 300 {
            sendPhoneContext()
        }
    }

    private func handleWatchEvent(_ data: Data) {
        if linkState != .ready {
            onLinkReady()
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let evt = json["evt"] as? String else { return }

        switch evt {
        case "FIND_PHONE":
            let active = json["active"] as? Bool ?? true
            if active {
                PhoneFindMyAlarmManager.shared.startAlarm()
            } else {
                PhoneFindMyAlarmManager.shared.stopAlarm()
            }

        case "CAMERA_OPEN":
            let status = RemoteCameraController.shared.handleWatchOpenRequest()
            sendCameraStatus(status)

        case "CAMERA_CAPTURE":
            let status = RemoteCameraController.shared.handleWatchCaptureRequest()
            sendCameraStatus(status)

        case "WATCH_FOUND":
            ringWatchTimeoutTask?.cancel()
            isRingingWatch = false

        case "APP_NAME":
            if let bundleId = json["app"] as? String,
               let realName = json["appName"] as? String {
                upsertDiscoveredApp(bundleId: bundleId, appName: realName)
                for idx in recentNotifications.indices where recentNotifications[idx].app == bundleId {
                    recentNotifications[idx].appName = realName
                }
            }

        case "NOTIF_LOG":
            guard let item = try? JSONDecoder().decode(WatchNotificationLogItem.self, from: data) else { return }
            recentNotifications.removeAll { $0.uid == item.uid }
            recentNotifications.insert(item, at: 0)
            if recentNotifications.count > 60 {
                recentNotifications = Array(recentNotifications.prefix(60))
            }
            upsertDiscoveredApp(bundleId: item.app, appName: item.appName)

        case "WATCH_CFG":
            var cfg = watchSettings
            if let hapRaw = json["hap"] as? String, let hap = WatchHapticStrength(rawValue: hapRaw) {
                cfg.hapticStrength = hap
            }
            if let priv = json["priv"] as? Bool { cfg.notificationPrivacy = priv }
            if let sil = json["sil"] as? Bool { cfg.allowSilentIosAlerts = sil }
            if let tileRaw = json["tile"] as? String, let tile = WatchTilePrimaryMetric(rawValue: tileRaw) {
                cfg.tileMetric = tile
            }
            if let goal = json["goal"] as? Int, goal >= 1000 {
                cfg.dailyStepGoal = goal
                HealthKitSyncManager.shared.updateStepGoal(goal)
            }
            if let net = json["net"] as? String { cfg.networkMode = net }
            if let pan = json["pan"] as? Bool { cfg.autoPanEnabled = pan }
            if let rec = json["rec"] as? Bool { cfg.autoReconnectEnabled = rec }
            if let flRaw = json["fl"] as? String, let fl = WatchFlashlightMode(rawValue: flRaw) {
                cfg.flashlightMode = fl
            }
            if let drift = json["drift"] as? Int64 {
                cfg.clockDriftMs = drift
            } else if let driftNum = json["drift"] as? NSNumber {
                cfg.clockDriftMs = driftNum.int64Value
            }
            if watchSettings != cfg {
                watchSettings = cfg
            }

        case "PRIORITY_SYNC":
            if let bundles = json["bundles"] as? [String] {
                priorityBundles = Set(bundles)
                defaults.set(bundles.sorted(), forKey: Keys.priority)
            }

        default:
            break
        }
    }

    private func onLinkReady() {
        guard linkState != .ready else { return }
        linkState = .ready
        serviceRetryCount = 0
        central.stopScan()
        nameScanTask?.cancel()
        retryTask?.cancel()
        if let p = peripheral {
            defaults.set(p.identifier.uuidString, forKey: Keys.watchId)
        }

        sendPhoneContext()
        sendJson(["cmd": "SET_BLOCKED", "bundles": Array(blockedBundles).sorted()])
        sendJson(["v": 2, "cmd": "SET_PRIORITY", "bundles": Array(priorityBundles).sorted()])
        sendJson(["v": 2, "cmd": "SET_WATCH_PREFS", "goal": HealthKitSyncManager.shared.dailyStepGoal])
        sendJson(["v": 2, "cmd": "GET_WATCH_CFG"])
        if let p = peripheral, let c = telemetryChar { p.readValue(for: c) }
        Task {
            await HealthKitSyncManager.shared.refreshBodyComposition()
            sendBodyComposition(HealthKitSyncManager.shared.bodyComposition)
        }
    }

    private func handleDisconnect(_ p: CBPeripheral) {
        resetCharacteristics()
        if !hasSubscribedWatchCentral && linkState != .bluetoothOff && linkState != .unauthorized {
            linkState = .searching
        }
        if central.state == .poweredOn {
            central.connect(p, options: [
                CBConnectPeripheralOptionNotifyOnConnectionKey: true,
                CBConnectPeripheralOptionNotifyOnDisconnectionKey: true
            ])
            startScanning()
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension WatchBleCentralManager: CBCentralManagerDelegate {

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            switch central.state {
            case .poweredOn:
                reconnect()
            case .poweredOff:
                resetCharacteristics()
                linkState = .bluetoothOff
            case .unauthorized:
                linkState = .unauthorized
            default:
                break
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        MainActor.assumeIsolated {
            guard let restored = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.first else { return }
            peripheral = restored
            restored.delegate = self
            if restored.state == .connected {
                linkState = .discovering
                discoverBridgeService(on: restored)
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        MainActor.assumeIsolated {
            let advServices = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
            let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
            let matchesService = advServices.contains(BridgeBleUUIDs.bridgeService)
            let nameLower = (advName ?? peripheral.name ?? "").lowercased()
            let matchesName = nameLower.contains("watch") || nameLower.contains("galaxy") || nameLower.contains("wear")
            guard matchesService || matchesName else { return }

            central.stopScan()
            nameScanTask?.cancel()
            if let advName, !advName.isEmpty { updateWatchName(advName) }
            connect(peripheral)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            guard peripheral.identifier == self.peripheral?.identifier else { return }
            if !linkState.isReady { linkState = .discovering }
            discoverBridgeService(on: peripheral)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            handleDisconnect(peripheral)
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        MainActor.assumeIsolated {
            guard peripheral.identifier == self.peripheral?.identifier else { return }
            handleDisconnect(peripheral)
        }
    }
}

// MARK: - CBPeripheralDelegate

extension WatchBleCentralManager: CBPeripheralDelegate {

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            if let service = peripheral.services?.first(where: { $0.uuid == BridgeBleUUIDs.bridgeService }) {
                peripheral.discoverCharacteristics([
                    BridgeBleUUIDs.telemetryChar,
                    BridgeBleUUIDs.commandConfigChar,
                    BridgeBleUUIDs.watchEventChar,
                    BridgeBleUUIDs.notifModeChar
                ], for: service)
                return
            }

            if !hasSubscribedWatchCentral {
                linkState = .missingService
            }
            serviceRetryCount += 1
            let delay = min(15.0, 2.5 * Double(serviceRetryCount))
            scheduleRetry(after: delay) { [weak self] in
                guard let self, let p = self.peripheral, p.state == .connected else {
                    self?.reconnect()
                    return
                }
                self.discoverBridgeService(on: p)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        MainActor.assumeIsolated {
            resetCharacteristics()
            discoverBridgeService(on: peripheral)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            for c in service.characteristics ?? [] {
                switch c.uuid {
                case BridgeBleUUIDs.telemetryChar:
                    telemetryChar = c
                    peripheral.setNotifyValue(true, for: c)
                case BridgeBleUUIDs.commandConfigChar:
                    commandChar = c
                case BridgeBleUUIDs.watchEventChar:
                    eventChar = c
                    peripheral.setNotifyValue(true, for: c)
                case BridgeBleUUIDs.notifModeChar:
                    notifModeChar = c
                    peripheral.setNotifyValue(true, for: c)
                    if let data = c.value, !data.isEmpty {
                        applyNotificationModeFromWatch(data)
                    }
                default:
                    break
                }
            }
            if commandChar != nil || telemetryChar != nil {
                onLinkReady()
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard error == nil, let data = characteristic.value, !data.isEmpty else { return }
            switch characteristic.uuid {
            case BridgeBleUUIDs.telemetryChar:
                handleTelemetry(data)
            case BridgeBleUUIDs.watchEventChar:
                handleWatchEvent(data)
            case BridgeBleUUIDs.notifModeChar:
                applyNotificationModeFromWatch(data)
            default:
                break
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            if error != nil, characteristic.uuid == BridgeBleUUIDs.commandConfigChar {
                resetCharacteristics()
                discoverBridgeService(on: peripheral)
            }
        }
    }
}

// MARK: - CBPeripheralManagerDelegate (Servidor GATT Local en el iPhone)

extension WatchBleCentralManager: CBPeripheralManagerDelegate {

    nonisolated func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        MainActor.assumeIsolated {
            if peripheral.state == .poweredOn {
                setupLocalPeripheralServiceIfNeeded()
            } else {
                isLocalServicePublished = false
                hasSubscribedWatchCentral = false
            }
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            if error == nil {
                isLocalServicePublished = true
                if !peripheral.isAdvertising {
                    peripheral.startAdvertising([
                        CBAdvertisementDataServiceUUIDsKey: [BridgeBleUUIDs.bridgeService],
                        CBAdvertisementDataLocalNameKey: "WatchBridgeIOS"
                    ])
                }
            } else {
                isLocalServicePublished = false
            }
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, willRestoreState dict: [String : Any]) {
        MainActor.assumeIsolated {
            setupLocalPeripheralServiceIfNeeded()
        }
    }

    nonisolated func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        MainActor.assumeIsolated {
            flushPendingPeripheralUpdates()
        }
    }

    nonisolated func peripheralManager(
        _ peripheral: CBPeripheralManager,
        central: CBCentral,
        didSubscribeTo characteristic: CBCharacteristic
    ) {
        MainActor.assumeIsolated {
            hasSubscribedWatchCentral = true
            bindCentralPeerIfNeeded(central.identifier)
            onLinkReady()
        }
    }

    nonisolated func peripheralManager(
        _ peripheral: CBPeripheralManager,
        central: CBCentral,
        didUnsubscribeFrom characteristic: CBCharacteristic
    ) {
        MainActor.assumeIsolated {
            hasSubscribedWatchCentral = false
            if self.peripheral?.state != .connected {
                linkState = .searching
            }
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        MainActor.assumeIsolated {
            hasSubscribedWatchCentral = true
            bindCentralPeerIfNeeded(request.central.identifier)
            if linkState != .ready { onLinkReady() }

            if request.characteristic.uuid == BridgeBleUUIDs.commandConfigChar,
               let data = try? JSONSerialization.data(withJSONObject: buildCombinedPhoneContextPayload()) {
                if request.offset < data.count {
                    request.value = data.subdata(in: request.offset..<data.count)
                    peripheral.respond(to: request, withResult: .success)
                    return
                }
            }
            request.value = Data()
            peripheral.respond(to: request, withResult: .success)
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        MainActor.assumeIsolated {
            hasSubscribedWatchCentral = true
            if let firstCentral = requests.first?.central {
                bindCentralPeerIfNeeded(firstCentral.identifier)
            }
            if linkState != .ready { onLinkReady() }

            for req in requests {
                if let val = req.value, !val.isEmpty {
                    switch req.characteristic.uuid {
                    case BridgeBleUUIDs.telemetryChar:
                        handleTelemetry(val)
                    case BridgeBleUUIDs.watchEventChar:
                        handleWatchEvent(val)
                    case BridgeBleUUIDs.notifModeChar:
                        applyNotificationModeFromWatch(val)
                    default:
                        break
                    }
                }
            }
            if let first = requests.first {
                peripheral.respond(to: first, withResult: .success)
            }
        }
    }
}
