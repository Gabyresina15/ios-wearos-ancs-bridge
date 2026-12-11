import SwiftUI

// MARK: - 1. Ajustes de Notificaciones (Modo, Privacidad en muñeca, Foco iOS, VIP y Apps)

struct NotificationsSettingsView: View {
    @ObservedObject var ble: WatchBleCentralManager
    @State private var searchText: String = ""

    private var filteredApps: [IosAppFilterCatalogItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return ble.discoveredApps }
        return ble.discoveredApps.filter {
            $0.name.lowercased().contains(query) || $0.bundleId.lowercased().contains(query)
        }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Modo global de alertas")
                        .font(.subheadline.weight(.semibold))
                    Picker("Modo", selection: Binding(
                        get: { ble.notificationMode },
                        set: { ble.setNotificationMode($0) }
                    )) {
                        ForEach(WatchNotificationMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(!ble.isConnected)

                    Text(modeCaption(ble.notificationMode))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)

                Toggle(isOn: Binding(
                    get: { ble.watchSettings.notificationPrivacy },
                    set: { ble.setNotificationPrivacy($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Privacidad en la muñeca")
                            .font(.subheadline.weight(.medium))
                        Text("Oculta título y mensaje en el reloj hasta tocar la alerta.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(WatchTheme.accentEmerald)

                Toggle(isOn: Binding(
                    get: { ble.watchSettings.allowSilentIosAlerts },
                    set: { ble.setAllowSilentIosAlerts($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Entregar alertas silenciosas de iOS")
                            .font(.subheadline.weight(.medium))
                        Text("Incluye notificaciones marcadas como resumen o silencio en Focus.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(WatchTheme.accentCyan)
            } header: {
                Text("Comportamiento en \(ble.watchName)")
            }

            Section {
                ForEach(filteredApps) { app in
                    let allowed = ble.isAllowed(app.bundleId)
                    let vip = ble.isPriority(app.bundleId)

                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(allowed ? WatchTheme.accentEmerald.opacity(0.18) : Color.gray.opacity(0.15))
                                .frame(width: 36, height: 36)
                            Image(systemName: app.symbol)
                                .foregroundStyle(allowed ? WatchTheme.accentEmerald : .secondary)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(app.name)
                                    .font(.body.weight(.medium))
                                if vip && allowed {
                                    Text("VIP")
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(WatchTheme.accentAmber.opacity(0.22))
                                        .foregroundStyle(WatchTheme.accentAmber)
                                        .clipShape(Capsule())
                                }
                            }
                            Text(vip && allowed ? "Háptica prominente ★" : app.bundleId)
                                .font(.caption2)
                                .foregroundStyle(vip && allowed ? WatchTheme.accentAmber : .secondary)
                                .lineLimit(1)
                        }

                        Spacer()

                        if allowed {
                            Button {
                                ble.setPriority(!vip, bundleId: app.bundleId)
                            } label: {
                                Image(systemName: vip ? "star.fill" : "star")
                                    .foregroundStyle(vip ? WatchTheme.accentAmber : .secondary)
                                    .padding(6)
                            }
                            .buttonStyle(.plain)
                        }

                        Toggle("", isOn: Binding(
                            get: { allowed },
                            set: { ble.setAllowed($0, bundleId: app.bundleId) }
                        ))
                        .labelsHidden()
                        .tint(WatchTheme.accentEmerald)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("Apps y Prioridad VIP")
            } footer: {
                Text("Tocá la estrella en cualquier app habilitada para aplicar vibración prioritaria en la muñeca.")
            }
        }
        .searchable(text: $searchText, prompt: "Buscar aplicación...")
        .scrollContentBackground(.hidden)
        .background(ChronographBackdrop())
        .navigationTitle("Notificaciones")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func modeCaption(_ mode: WatchNotificationMode) -> String {
        guard ble.isConnected else {
            return "El selector se habilita al conectar \(ble.watchName). El reloj conserva el último modo elegido."
        }
        switch mode {
        case .normal: return "Los mensajes suenan y vibran en \(ble.watchName)."
        case .mute: return "Las alertas llegan silenciosamente sin vibración ni tono."
        case .dnd: return "No se solicitan ni publican alertas nuevas en el reloj."
        }
    }
}

// MARK: - 2. Sonido y Háptica (Estilo Apple Watch Sounds & Haptics)

struct SoundsAndHapticsSettingsView: View {
    @ObservedObject var ble: WatchBleCentralManager

    var body: some View {
        List {
            Section {
                Picker("Modo de alertas", selection: Binding(
                    get: { ble.notificationMode },
                    set: { ble.setNotificationMode($0) }
                )) {
                    ForEach(WatchNotificationMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(!ble.isConnected)
            } header: {
                Text("Silencio y No Molestar")
            }

            Section {
                ForEach(WatchHapticStrength.allCases, id: \.self) { option in
                    let selected = ble.watchSettings.hapticStrength == option
                    Button {
                        ble.setHapticStrength(option)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: option.symbol)
                                .foregroundStyle(selected ? WatchTheme.accentEmerald : .secondary)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                Text(option.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if selected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(WatchTheme.accentEmerald)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Button {
                    ble.testWatchHaptic()
                } label: {
                    Label("Probar vibración en \(ble.watchName)", systemImage: "iphone.radiowaves.left.and.right")
                        .font(.subheadline.bold())
                        .foregroundStyle(WatchTheme.accentCyan)
                }
                .disabled(!ble.isConnected)
            } header: {
                Text("Fuerza háptica en la muñeca")
            } footer: {
                Text("Prominente ejecuta un pre-pulso más firme similar al Haptic Prominente de watchOS.")
            }

            Section {
                Button {
                    ble.toggleFindWatch()
                } label: {
                    Label(
                        ble.isRingingWatch ? "Detener alarma del reloj" : "Hacer sonar el reloj ahora",
                        systemImage: ble.isRingingWatch ? "speaker.slash.fill" : "bell.and.waves.left.and.right.fill"
                    )
                    .foregroundStyle(ble.isRingingWatch ? WatchTheme.accentCoral : .white)
                }
            } header: {
                Text("Altavoz del reloj")
            }
        }
        .scrollContentBackground(.hidden)
        .background(ChronographBackdrop())
        .navigationTitle("Sonido y Háptica")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 3. Tarjetas (Tiles), Pantalla y Linterna (Estilo Galaxy Wearable)

struct TilesAndDisplaySettingsView: View {
    @ObservedObject var ble: WatchBleCentralManager
    @ObservedObject var health: HealthKitSyncManager

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                liveTilePreviewCard
                tileMetricSelectorCard
                flashlightControlCard
                watchScreensMapCard
            }
            .padding(16)
        }
        .background(ChronographBackdrop())
        .navigationTitle("Tarjetas y Pantalla")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var liveTilePreviewCard: some View {
        VStack(spacing: 12) {
            Text("Vista previa en vivo del Tile Wear OS")
                .font(.caption.bold())
                .foregroundStyle(.secondary)

            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.14, green: 0.155, blue: 0.19), Color(red: 0.055, green: 0.06, blue: 0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 214, height: 214)
                    .overlay(Circle().stroke(WatchTheme.glassRimGradient, lineWidth: 1.5))

                Circle()
                    .stroke(WatchTheme.titaniumRing, lineWidth: 6)
                    .frame(width: 196, height: 196)

                Circle()
                    .trim(from: 0.54, to: 0.67)
                    .stroke(WatchTheme.accentCyan, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .frame(width: 196, height: 196)

                Circle()
                    .trim(from: 0.80, to: 0.93)
                    .stroke(WatchTheme.accentEmerald, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .frame(width: 196, height: 196)

                Circle()
                    .trim(from: 0.19, to: 0.31)
                    .stroke(WatchTheme.accentTeal, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .frame(width: 196, height: 196)

                Circle()
                    .fill(Color.black)
                    .frame(width: 174, height: 174)

                VStack(spacing: 6) {
                    Text(UIDevice.current.name)
                        .font(.caption.bold())
                        .foregroundStyle(WatchTheme.brushedSilverGradient)
                        .lineLimit(1)
                    let batText = UIDevice.current.batteryLevel >= 0
                        ? "\(Int((UIDevice.current.batteryLevel * 100).rounded()))%"
                        : "--%"
                    HStack(spacing: 4) {
                        RadarHaloNode(isConnected: ble.isConnected, size: 9)
                        Text("\(ble.linkState.title) • \(batText)")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(WatchTheme.accentEmerald)
                    }

                    HStack(spacing: 6) {
                        Image(systemName: "figure.walk")
                        Text("\(ble.telemetry.steps)")
                        Image(systemName: "heart.fill")
                            .foregroundStyle(WatchTheme.accentCoral)
                        Text(ble.telemetry.hr > 0 ? "\(ble.telemetry.hr) BPM" : "--")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(WatchTheme.accentCyan)
                    .padding(.top, 4)

                    Text(tileBottomPreviewText)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(WatchTheme.accentTeal)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .chronographCard(cornerRadius: 24)
    }

    private var tileBottomPreviewText: String {
        switch ble.watchSettings.tileMetric {
        case .health:
            if let wt = health.bodyComposition.weightKg {
                return String(format: "%.1f kg • Apple Health", wt)
            }
            return "Modo: \(ble.notificationMode.title)"
        case .activity:
            let goal = max(1000, ble.watchSettings.dailyStepGoal)
            let pct = min(999, (ble.telemetry.steps * 100) / goal)
            let kcal = Int(Double(ble.telemetry.steps) * 0.042)
            return "\(pct)% meta • \(kcal) kcal"
        case .agenda:
            return "Próximo evento del iPhone"
        }
    }

    private var tileMetricSelectorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Complicación inferior del Tile")
                .font(.subheadline.bold())
                .foregroundStyle(.white)

            ForEach(WatchTilePrimaryMetric.allCases, id: \.self) { metric in
                let selected = ble.watchSettings.tileMetric == metric
                Button {
                    ble.setTilePrimaryMetric(metric)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: metric.symbol)
                            .foregroundStyle(selected ? WatchTheme.accentCyan : .secondary)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(metric.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Text(metric.subtitle)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(WatchTheme.accentEmerald)
                        }
                    }
                    .padding(12)
                    .background(selected ? WatchTheme.cardElevated : WatchTheme.bgObsidian.opacity(0.6))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
        }
        .padding(16)
        .chronographCard(cornerRadius: 24)
    }

    private var flashlightControlCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Linterna en el reloj", systemImage: "flashlight.on.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                Spacer()
                Text(ble.watchSettings.flashlightMode.title)
                    .font(.caption2.bold())
                    .foregroundStyle(ble.watchSettings.flashlightMode == .off ? .secondary : WatchTheme.accentAmber)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(WatchFlashlightMode.allCases, id: \.self) { mode in
                    let selected = ble.watchSettings.flashlightMode == mode
                    Button {
                        ble.setWatchFlashlight(mode)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: mode.symbol)
                            Text(mode.title)
                        }
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(selected ? WatchTheme.accentAmber.opacity(0.24) : WatchTheme.cardElevated)
                        .foregroundStyle(selected ? WatchTheme.accentAmber : .white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
        }
        .padding(16)
        .chronographCard(cornerRadius: 24)
    }

    private var watchScreensMapCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pantallas del reloj (4 vistas)")
                .font(.subheadline.bold())
                .foregroundStyle(.white)

            HStack(spacing: 8) {
                screenChip(index: "1", title: "Bandeja", color: WatchTheme.accentPurple)
                screenChip(index: "2", title: "Mi iPhone", color: WatchTheme.accentEmerald)
                screenChip(index: "3", title: "Panel", color: WatchTheme.accentAmber)
                screenChip(index: "4", title: "Salud", color: WatchTheme.accentCyan)
            }
        }
        .padding(16)
        .chronographCard(cornerRadius: 24)
    }

    private func screenChip(index: String, title: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(index)
                .font(.caption2.bold())
                .foregroundStyle(color)
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(WatchTheme.cardElevated)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - 4. Conectividad, Batería y Diagnóstico

struct ConnectivityAndCareSettingsView: View {
    @ObservedObject var ble: WatchBleCentralManager
    @ObservedObject var alarm: PhoneFindMyAlarmManager

    private var phoneBatteryPct: Int {
        let level = UIDevice.current.batteryLevel
        return level >= 0 ? Int((level * 100).rounded()) : -1
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 16) {
                    batteryTile(
                        title: ble.watchName,
                        pct: ble.telemetry.hasData ? ble.telemetry.bat : -1,
                        charging: ble.telemetry.chg,
                        tint: WatchTheme.accentEmerald
                    )
                    batteryTile(
                        title: "Este iPhone",
                        pct: phoneBatteryPct,
                        charging: UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full,
                        tint: WatchTheme.accentCyan
                    )
                }
                .padding(.vertical, 4)
            } header: {
                Text("Batería Dual")
            }

            Section {
                linkRow(title: "ANCS / AMS Nativo", value: ble.linkState.title, ok: ble.isConnected)
                linkRow(title: "Audio de llamadas HFP", value: ble.telemetry.hfp ? "Conectado" : "En espera", ok: ble.telemetry.hfp)
                linkRow(title: "Red del reloj", value: ble.watchSettings.networkDisplayTitle, ok: ble.watchSettings.networkMode != "off")

                Toggle(isOn: Binding(
                    get: { ble.watchSettings.autoPanEnabled },
                    set: { ble.setAutoPanEnabled($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Internet vía Bluetooth PAN")
                            .font(.subheadline.weight(.medium))
                        Text("Permite al reloj compartir datos si no hay Wi-Fi.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(WatchTheme.accentEmerald)
            } header: {
                Text("Estado del enlace")
            }

            Section {
                HStack {
                    Text("Desfase reloj ↔ iPhone (CTS)")
                        .font(.subheadline)
                    Spacer()
                    Text("\(ble.watchSettings.clockDriftMs) ms")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Button {
                    ble.syncWatchTimeAndContext()
                } label: {
                    Label("Sincronizar hora y contexto ahora", systemImage: "clock.arrow.2.circlepath")
                        .foregroundStyle(WatchTheme.accentCyan)
                }

                Button {
                    alarm.triggerFindPhoneAlarm()
                } label: {
                    Label(alarm.isRinging ? "Detener alarma local" : "Probar sirena local en iPhone", systemImage: "megaphone.fill")
                        .foregroundStyle(alarm.isRinging ? WatchTheme.accentCoral : .white)
                }
            } header: {
                Text("Sincronización y diagnóstico")
            }
        }
        .scrollContentBackground(.hidden)
        .background(ChronographBackdrop())
        .navigationTitle("Conexión y Batería")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func batteryTile(title: String, pct: Int, charging: Bool, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(pct >= 0 ? "\(pct)%" : "--%")
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                if charging {
                    Image(systemName: "bolt.fill")
                        .foregroundStyle(WatchTheme.accentAmber)
                }
            }
            ProgressView(value: Double(max(0, min(100, pct))), total: 100)
                .tint(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(WatchTheme.cardElevated)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func linkRow(title: String, value: String, ok: Bool) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
            Spacer()
            HStack(spacing: 5) {
                Circle()
                    .fill(ok ? WatchTheme.accentEmerald : WatchTheme.accentAmber)
                    .frame(width: 7, height: 7)
                Text(value)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ok ? WatchTheme.accentEmerald : .secondary)
            }
        }
    }
}
