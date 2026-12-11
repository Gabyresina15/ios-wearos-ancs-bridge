import SwiftUI

struct ContentView: View {
    @StateObject private var ble = WatchBleCentralManager.shared
    @StateObject private var health = HealthKitSyncManager.shared
    @StateObject private var alarm = PhoneFindMyAlarmManager.shared
    @StateObject private var camera = RemoteCameraController.shared

    @State private var selectedTab: Int = 0
    @State private var showBodyCompSheet: Bool = false
    @State private var showStepGoalSheet: Bool = false
    @State private var inboxSearchText: String = ""

    @State private var inputWeightKg: String = ""
    @State private var inputFatPct: String = ""
    @State private var inputHeightCm: String = ""
    @State private var draftStepGoal: Int = 8000

    var body: some View {
        ZStack(alignment: .top) {
            ChronographBackdrop()

            TabView(selection: $selectedTab) {
                myWatchTab
                    .tabItem {
                        Label("Mi Reloj", systemImage: "applewatch.watchface")
                    }
                    .tag(0)

                fitnessAndHealthTab
                    .tabItem {
                        Label("Fitness", systemImage: "figure.run.circle.fill")
                    }
                    .tag(1)

                alertsTab
                    .tabItem {
                        Label("Alertas", systemImage: "bell.badge.fill")
                    }
                    .tag(2)

                recentInboxTab
                    .tabItem {
                        Label("Bandeja", systemImage: "tray.full.fill")
                    }
                    .tag(3)
            }
            .tint(WatchTheme.accentEmerald)

            if alarm.isRinging {
                findMyPhoneBanner
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showBodyCompSheet) {
            bodyCompEditorSheet
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showStepGoalSheet) {
            stepGoalEditorSheet
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .fullScreenCover(isPresented: $camera.isPresented) {
            RemoteCameraScreen()
        }
        .onAppear {
            health.requestAuthorizationIfNeeded()
            ble.requestCalendarAccess()
            ble.reconnect()
        }
    }

    // MARK: - Banner Alarma "Buscar mi iPhone"

    private var findMyPhoneBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.wave.3.fill")
                .font(.title2)
                .foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 2) {
                Text("Alarma de búsqueda activa")
                    .font(.headline)
                    .foregroundStyle(.white)
                Text("Disparada desde \(ble.watchName)")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
            }
            Spacer()
            Button("Detener") {
                alarm.stopAlarm()
                ble.notifyPhoneAlarmStopped()
            }
            .buttonStyle(.borderedProminent)
            .tint(.black)
        }
        .padding(16)
        .background(WatchTheme.accentCoral.gradient)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .shadow(color: WatchTheme.accentCoral.opacity(0.5), radius: 14, y: 6)
    }

    // =========================================================================
    // PESTAÑA 1: MI RELOJ (GALAXY WEARABLE QUICK PANEL + APPLE WATCH SETTINGS)
    // =========================================================================

    private var myWatchTab: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    WatchBezelHeroCard(ble: ble)
                    GalaxyQuickPanelCard(ble: ble)
                    mediaRemoteCard
                    watchSettingsGroupCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 32)
            }
            .background(ChronographBackdrop())
            .navigationTitle("Watch Bridge")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var watchSettingsGroupCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("AJUSTES DEL RELOJ")
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

            VStack(spacing: 0) {
                NavigationLink {
                    NotificationsSettingsView(ble: ble)
                } label: {
                    AppleSettingsRow(
                        title: "Notificaciones y Privacidad",
                        subtitle: ble.watchSettings.notificationPrivacy ? "Privacidad en muñeca activa" : "Modo \(ble.notificationMode.title) • Filtro por apps",
                        icon: "bell.badge.fill",
                        iconBg: WatchTheme.accentCoral,
                        trailingText: ble.notificationMode.title
                    )
                }

                Divider().background(WatchTheme.cardStroke).padding(.leading, 44)

                NavigationLink {
                    SoundsAndHapticsSettingsView(ble: ble)
                } label: {
                    AppleSettingsRow(
                        title: "Sonido y Háptica",
                        subtitle: "Intensidad de muñeca y alarma",
                        icon: "speaker.wave.2.fill",
                        iconBg: WatchTheme.accentPurple,
                        trailingText: ble.watchSettings.hapticStrength.title
                    )
                }

                Divider().background(WatchTheme.cardStroke).padding(.leading, 44)

                NavigationLink {
                    TilesAndDisplaySettingsView(ble: ble, health: health)
                } label: {
                    AppleSettingsRow(
                        title: "Tarjetas (Tiles) y Pantalla",
                        subtitle: "Complicación del Tile y linterna",
                        icon: "square.grid.2x2.fill",
                        iconBg: WatchTheme.accentCyan,
                        trailingText: ble.watchSettings.tileMetric.title
                    )
                }

                Divider().background(WatchTheme.cardStroke).padding(.leading, 44)

                NavigationLink {
                    ConnectivityAndCareSettingsView(ble: ble, alarm: alarm)
                } label: {
                    AppleSettingsRow(
                        title: "Conexión, Batería y Hora",
                        subtitle: "BLE Dual-Role, HFP, PAN y diagnóstico",
                        icon: "antenna.radiowaves.left.and.right",
                        iconBg: WatchTheme.accentEmerald,
                        trailingText: ble.watchSettings.networkDisplayTitle
                    )
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .chronographCard(cornerRadius: 24)
        }
    }

    // MARK: - Control Multimedia Sincronizado (AMS)

    private var mediaRemoteCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .stroke(WatchTheme.titaniumRing, lineWidth: 2)
                            .frame(width: 22, height: 22)
                        Circle()
                            .trim(from: 0.1, to: 0.72)
                            .stroke(
                                ble.telemetry.isMediaIdle ? WatchTheme.accentCyan : WatchTheme.accentEmerald,
                                style: StrokeStyle(lineWidth: 2, lineCap: .round)
                            )
                            .frame(width: 22, height: 22)
                        Image(systemName: "music.note")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Text("Control Multimedia")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let vol = ble.telemetry.mVol {
                    HStack(spacing: 4) {
                        Image(systemName: "speaker.wave.2.fill")
                        Text("\(vol)%")
                    }
                    .font(.caption2.bold())
                    .foregroundStyle(WatchTheme.accentCyan)
                } else {
                    Text(ble.watchName)
                        .font(.caption2)
                        .foregroundStyle(WatchTheme.accentCyan)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                if ble.telemetry.isMediaIdle {
                    Text("Nada sonando en este iPhone")
                        .font(.subheadline.bold())
                        .foregroundStyle(WatchTheme.brushedSilverGradient)
                    if !ble.telemetry.mTitle.isEmpty || !ble.telemetry.mArtist.isEmpty {
                        Text([ble.telemetry.mTitle, ble.telemetry.mArtist].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } else {
                    Text(ble.telemetry.mTitle.isEmpty ? "Reproduciendo" : ble.telemetry.mTitle)
                        .font(.subheadline.bold())
                        .foregroundStyle(WatchTheme.brushedSilverGradient)
                        .lineLimit(1)
                    Text(ble.telemetry.mArtist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            HStack(spacing: 10) {
                mediaButton(icon: "speaker.minus.fill", action: "VOLUME_DOWN")
                mediaButton(icon: "backward.fill", action: "PREVIOUS_TRACK")
                Button {
                    ChronoHaptics.tap()
                    ble.sendMediaCommand(ble.telemetry.isMediaIdle ? "PLAY" : "PAUSE")
                } label: {
                    if ble.telemetry.isMediaIdle {
                        Text("Reproducir en el iPhone")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                LinearGradient(colors: [WatchTheme.accentCyan, WatchTheme.accentEmerald], startPoint: .leading, endPoint: .trailing)
                            )
                            .foregroundStyle(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    } else {
                        Image(systemName: "pause.fill")
                            .font(.body.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                LinearGradient(colors: [WatchTheme.accentCyan, WatchTheme.accentEmerald], startPoint: .leading, endPoint: .trailing)
                            )
                            .foregroundStyle(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                mediaButton(icon: "forward.fill", action: "NEXT_TRACK")
                mediaButton(icon: "speaker.plus.fill", action: "VOLUME_UP")
            }
        }
        .padding(16)
        .chronographCard(cornerRadius: 24)
    }

    private func mediaButton(icon: String, action: String) -> some View {
        Button {
            ChronoHaptics.tap()
            ble.sendMediaCommand(action)
        } label: {
            Image(systemName: icon)
                .font(.caption.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(WatchTheme.cardElevated)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(WatchTheme.cardStroke, lineWidth: 1)
                )
        }
    }

    // =========================================================================
    // PESTAÑA 2: FITNESS Y APPLE HEALTH (ANILLOS + PULSO + COMPOSICIÓN)
    // =========================================================================

    private var fitnessAndHealthTab: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    fitnessRingsCard
                    bodyCompositionCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 32)
            }
            .background(ChronographBackdrop())
            .navigationTitle("Fitness & Health")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var fitnessRingsCard: some View {
        let steps = ble.telemetry.steps
        let goal = max(1000, ble.watchSettings.dailyStepGoal)
        let stepsProgress = Double(steps) / Double(goal)
        let activeKcal = Int(Double(steps) * 0.042)
        let kcalGoal = max(120, Int(Double(goal) * 0.042))
        let kcalProgress = Double(activeKcal) / Double(kcalGoal)
        let distanceKm = Double(steps) * 0.00076
        let distanceGoalKm = max(1.0, Double(goal) * 0.00076)
        let distanceProgress = distanceKm / distanceGoalKm
        let pctLabel = "\(min(999, (steps * 100) / goal))%"

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Anillos de \(ble.watchName)", systemImage: "figure.run.circle.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer()
                Button {
                    draftStepGoal = goal
                    showStepGoalSheet = true
                } label: {
                    Text("Meta: \(goal)")
                        .font(.caption2.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(WatchTheme.accentEmerald.opacity(0.18))
                        .foregroundStyle(WatchTheme.accentEmerald)
                        .clipShape(Capsule())
                }
            }

            HStack(spacing: 18) {
                ActivityRingsView(
                    stepsProgress: stepsProgress,
                    kcalProgress: kcalProgress,
                    distanceProgress: distanceProgress,
                    percentText: pctLabel
                )

                VStack(alignment: .leading, spacing: 10) {
                    ringStatRow(
                        icon: "figure.walk",
                        title: "Pasos",
                        value: "\(steps) / \(goal)",
                        tint: WatchTheme.accentEmerald
                    )
                    ringStatRow(
                        icon: "flame.fill",
                        title: "Calorías",
                        value: "\(activeKcal) kcal",
                        tint: WatchTheme.accentCoral
                    )
                    ringStatRow(
                        icon: "location.fill",
                        title: "Distancia",
                        value: String(format: "%.2f km", distanceKm),
                        tint: WatchTheme.accentCyan
                    )
                }
                Spacer(minLength: 0)
            }

            Divider().background(WatchTheme.cardStroke)

            HStack {
                HStack(spacing: 10) {
                    Image(systemName: "heart.fill")
                        .font(.title3)
                        .foregroundStyle(WatchTheme.accentCoral)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(ble.telemetry.hr > 0 ? "\(ble.telemetry.hr) BPM" : "Sin dato aún")
                            .font(.headline.bold())
                            .foregroundStyle(.white)
                        Text("Último pulso recibido del reloj")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    ble.measureWatchHeartRate()
                } label: {
                    Label("Medir BPM", systemImage: "waveform.path.ecg")
                        .font(.caption2.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(WatchTheme.accentCoral.opacity(0.22))
                        .foregroundStyle(WatchTheme.accentCoral)
                        .clipShape(Capsule())
                }
            }
        }
        .padding(18)
        .chronographCard(cornerRadius: 26)
    }

    private func ringStatRow(icon: String, title: String, value: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption.bold())
                .foregroundStyle(tint)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.caption.bold())
                    .foregroundStyle(.white)
            }
        }
    }

    private var bodyCompositionCard: some View {
        let comp = health.bodyComposition
        let weightText = comp.weightKg.map { String(format: "%.1f", $0) } ?? "--"
        let fatText = comp.bodyFatPercent.map { String(format: "%.1f", $0) } ?? "--"
        let bmiText = comp.bmi.map { String(format: "%.1f", $0) } ?? "--"
        let leanText = comp.leanMassKg.map { String(format: "%.1f", $0) } ?? "--"

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: "scalemass.fill")
                            .foregroundStyle(WatchTheme.accentCyan)
                        Text("Composición corporal")
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                    }
                    if let measuredAt = comp.measuredAt {
                        Text("Última medición: \(measuredAt.formatted(date: .abbreviated, time: .shortened)) • \(ble.watchName)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Leé Apple Health o cargá una medición para verla en \(ble.watchName)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                metricTile(title: "Peso Corporal", value: weightText, unit: "kg", tint: WatchTheme.accentCyan)
                metricTile(title: "Grasa Corporal", value: fatText, unit: "%", tint: WatchTheme.accentAmber)
                metricTile(title: "IMC (BMI)", value: bmiText, unit: "kg/m²", tint: WatchTheme.accentEmerald)
                metricTile(title: "Masa Magra", value: leanText, unit: "kg", tint: .purple)
            }

            HStack(spacing: 10) {
                Button {
                    prepareBodyCompInputs()
                    showBodyCompSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                        Text("Cargar medición")
                    }
                    .font(.caption.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(WatchTheme.accentCyan.opacity(0.22))
                    .foregroundStyle(WatchTheme.accentCyan)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(WatchTheme.accentCyan.opacity(0.45), lineWidth: 1)
                    )
                }

                Button {
                    Task {
                        await health.refreshBodyComposition()
                        ble.sendBodyComposition(health.bodyComposition)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise.heart.fill")
                        Text("Leer Apple Health")
                    }
                    .font(.caption.bold())
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(WatchTheme.cardElevated)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
        }
        .padding(18)
        .chronographCard(cornerRadius: 26, highlight: WatchTheme.accentCyan)
    }

    private func metricTile(title: String, value: String, unit: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.title2.bold())
                    .foregroundStyle(tint)
                Text(unit)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(WatchTheme.cardElevated)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Editores (Composición Corporal y Meta de Pasos)

    private var bodyCompEditorSheet: some View {
        NavigationStack {
            Form {
                Section("Medición de composición corporal") {
                    HStack {
                        Text("Peso corporal (kg)")
                        Spacer()
                        TextField("Ej: 76.4", text: $inputWeightKg)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("Grasa corporal (%)")
                        Spacer()
                        TextField("Ej: 18.5", text: $inputFatPct)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("Tu altura (cm, para IMC)")
                        Spacer()
                        TextField("Ej: 175", text: $inputHeightCm)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                }

                Section {
                    Button {
                        saveBodyCompSheetValues()
                    } label: {
                        HStack {
                            Spacer()
                            Label("Guardar y enviar a \(ble.watchName)", systemImage: "paperplane.fill")
                                .font(.subheadline.bold())
                            Spacer()
                        }
                    }
                    .tint(WatchTheme.accentEmerald)
                } footer: {
                    Text("Calcula automáticamente tu IMC y tu masa magra y actualiza la tarjeta en \(ble.watchName).")
                }
            }
            .navigationTitle("Composición corporal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { showBodyCompSheet = false }
                }
            }
        }
    }

    private var stepGoalEditorSheet: some View {
        NavigationStack {
            Form {
                Section("Meta diaria en \(ble.watchName)") {
                    Stepper("\(draftStepGoal) pasos", value: $draftStepGoal, in: 1000...50000, step: 500)
                        .font(.headline)
                    HStack(spacing: 8) {
                        ForEach([5000, 8000, 10000, 12000], id: \.self) { preset in
                            Button("\(preset / 1000)k") {
                                draftStepGoal = preset
                            }
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(draftStepGoal == preset ? WatchTheme.accentEmerald : WatchTheme.cardElevated)
                            .foregroundStyle(draftStepGoal == preset ? .black : .white)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section {
                    Button {
                        ble.setDailyStepGoal(draftStepGoal)
                        showStepGoalSheet = false
                    } label: {
                        HStack {
                            Spacer()
                            Label("Aplicar meta al reloj y Tile", systemImage: "checkmark.circle.fill")
                                .font(.subheadline.bold())
                            Spacer()
                        }
                    }
                    .tint(WatchTheme.accentEmerald)
                }
            }
            .navigationTitle("Meta de Pasos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { showStepGoalSheet = false }
                }
            }
        }
    }

    private func prepareBodyCompInputs() {
        if let w = health.bodyComposition.weightKg {
            inputWeightKg = String(format: "%.1f", w)
        }
        if let f = health.bodyComposition.bodyFatPercent {
            inputFatPct = String(format: "%.1f", f)
        }
        inputHeightCm = String(format: "%.0f", health.userHeightCm)
    }

    private func saveBodyCompSheetValues() {
        let cleanWeight = inputWeightKg.replacingOccurrences(of: ",", with: ".")
        let cleanFat = inputFatPct.replacingOccurrences(of: ",", with: ".")
        let cleanHeight = inputHeightCm.replacingOccurrences(of: ",", with: ".")

        guard let w = Double(cleanWeight), w > 15 else { return }
        let f = Double(cleanFat)
        let h = Double(cleanHeight)

        health.saveBodyMeasurement(weightKg: w, bodyFatPercent: f, heightCm: h, source: "Apple Health")
        ble.sendBodyComposition(health.bodyComposition)
        showBodyCompSheet = false
    }

    // =========================================================================
    // PESTAÑA 3: ALERTAS (MODO, PRIVACIDAD, VIP Y FILTRO POR APPS)
    // =========================================================================

    private var alertsTab: some View {
        NavigationStack {
            NotificationsSettingsView(ble: ble)
        }
    }

    // =========================================================================
    // PESTAÑA 4: BANDEJA EN VIVO DE MENSAJES DEL RELOJ
    // =========================================================================

    private var filteredInbox: [WatchNotificationLogItem] {
        let q = inboxSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return ble.recentNotifications }
        return ble.recentNotifications.filter {
            $0.appName.lowercased().contains(q) ||
            $0.title.lowercased().contains(q) ||
            $0.msg.lowercased().contains(q)
        }
    }

    private var recentInboxTab: some View {
        NavigationStack {
            Group {
                if filteredInbox.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "tray.fill")
                            .font(.system(size: 40))
                            .foregroundStyle(.secondary)
                        Text(ble.recentNotifications.isEmpty ? "Sin notificaciones recientes" : "Sin coincidencias")
                            .font(.headline)
                            .foregroundStyle(.white)
                        Text("Aquí verás el registro en vivo de los mensajes recibidos en \(ble.watchName).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(ChronographBackdrop())
                } else {
                    List {
                        ForEach(filteredInbox) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(item.appName)
                                        .font(.caption.bold())
                                        .foregroundStyle(WatchTheme.accentCyan)
                                    Spacer()
                                    Text(item.date.formatted(date: .omitted, time: .shortened))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Text(item.title)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.white)
                                if !item.msg.isEmpty {
                                    Text(item.msg)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(3)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .background(ChronographBackdrop())
                }
            }
            .searchable(text: $inboxSearchText, prompt: "Buscar mensajes...")
            .navigationTitle("Bandeja")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !ble.recentNotifications.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Limpiar") {
                            ble.clearRecentNotifications()
                        }
                        .foregroundStyle(WatchTheme.accentCoral)
                    }
                }
            }
        }
    }
}
