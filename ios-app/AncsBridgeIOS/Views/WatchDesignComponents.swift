import SwiftUI

enum WatchTheme {
    static let bgObsidian = Color(red: 0.04, green: 0.04, blue: 0.055)
    static let cardSurface = Color(red: 0.08, green: 0.085, blue: 0.11)
    static let cardElevated = Color(red: 0.11, green: 0.12, blue: 0.155)
    static let cardStroke = Color.white.opacity(0.08)

    static let accentEmerald = Color(red: 0.06, green: 0.72, blue: 0.50)
    static let accentCyan = Color(red: 0.02, green: 0.71, blue: 0.83)
    static let accentCoral = Color(red: 0.96, green: 0.25, blue: 0.37)
    static let accentAmber = Color(red: 0.96, green: 0.62, blue: 0.04)
    static let accentPurple = Color(red: 0.66, green: 0.33, blue: 0.97)
    static let accentIndigo = Color(red: 0.38, green: 0.40, blue: 0.95)
}

// MARK: - Hero Card Unificado (Bisel Galaxy Watch Classic + Apple Watch Studio)

struct WatchBezelHeroCard: View {
    @ObservedObject var ble: WatchBleCentralManager

    private var batteryFraction: Double {
        let bat = max(0, min(100, ble.telemetry.bat))
        return bat > 0 ? Double(bat) / 100.0 : 0.0
    }

    private var modeSymbol: String {
        switch ble.notificationMode {
        case .normal: return "bell.fill"
        case .mute: return "bell.slash.fill"
        case .dnd: return "moon.fill"
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 16) {
                watchHardwareDial

                VStack(alignment: .leading, spacing: 6) {
                    Text(ble.watchName)
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Circle()
                            .fill(ble.isConnected ? WatchTheme.accentEmerald : WatchTheme.accentAmber)
                            .frame(width: 8, height: 8)
                        Text(ble.linkState.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ble.isConnected ? WatchTheme.accentEmerald : .secondary)
                    }

                    HStack(spacing: 6) {
                        statusPill(
                            text: ble.telemetry.hfp ? "HFP Listo" : "ANCS",
                            icon: ble.telemetry.hfp ? "phone.wave.2.fill" : "bolt.horizontal.circle.fill",
                            tint: WatchTheme.accentCyan
                        )
                        statusPill(
                            text: ble.watchSettings.networkDisplayTitle,
                            icon: ble.watchSettings.networkMode == "wifi" ? "wifi" : "antenna.radiowaves.left.and.right",
                            tint: WatchTheme.accentEmerald
                        )
                    }

                    HStack(spacing: 6) {
                        Image(systemName: ble.telemetry.chg ? "bolt.batteryblock.fill" : "battery.100")
                            .foregroundStyle(ble.telemetry.bat > 20 ? WatchTheme.accentEmerald : WatchTheme.accentCoral)
                        Text(ble.telemetry.bat > 0 ? "\(ble.telemetry.bat)%" : "--%")
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                        Text(ble.telemetry.chg ? "• Cargando" : "• Reloj")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 0)
            }

            if !ble.isConnected {
                HStack(spacing: 10) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(WatchTheme.accentCyan)
                    Text("Abrí Watch Bridge en \(ble.watchName) o tocá Reconectar para enlazar al instante.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(10)
                .background(WatchTheme.cardElevated)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            if !ble.isConnected {
                Button {
                    ble.reconnect()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                        Text(ble.isSyncing ? "Reconectando…" : "Reconectar")
                    }
                    .font(.caption.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(
                        LinearGradient(
                            colors: [WatchTheme.accentEmerald.opacity(0.28), WatchTheme.accentCyan.opacity(0.28)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(WatchTheme.accentEmerald.opacity(0.5), lineWidth: 1)
                    )
                }
            }
        }
        .padding(18)
        .background(WatchTheme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 26))
        .overlay(
            RoundedRectangle(cornerRadius: 26)
                .stroke(WatchTheme.cardStroke, lineWidth: 1)
        )
    }

    private var watchHardwareDial: some View {
        ZStack {
            // Botones laterales estilo Galaxy Watch Classic
            VStack(spacing: 28) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 5, height: 14)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 5, height: 14)
            }
            .offset(x: 56)

            // Cuerpo exterior + marcas de bisel giratorio
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.16, green: 0.17, blue: 0.21), Color(red: 0.06, green: 0.06, blue: 0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 112, height: 112)
                .overlay(
                    Circle().stroke(Color.white.opacity(0.14), lineWidth: 1.5)
                )

            ForEach(0..<12, id: \.self) { idx in
                Rectangle()
                    .fill(idx % 3 == 0 ? WatchTheme.accentCyan.opacity(0.75) : Color.white.opacity(0.22))
                    .frame(width: idx % 3 == 0 ? 2 : 1, height: idx % 3 == 0 ? 6 : 4)
                    .offset(y: -50)
                    .rotationEffect(.degrees(Double(idx) * 30))
            }

            // Aro de batería en tiempo real
            Circle()
                .stroke(Color.white.opacity(0.08), lineWidth: 4)
                .frame(width: 92, height: 92)

            Circle()
                .trim(from: 0, to: ble.telemetry.bat > 0 ? batteryFraction : 0.08)
                .stroke(
                    LinearGradient(
                        colors: ble.isConnected
                            ? [WatchTheme.accentEmerald, WatchTheme.accentCyan]
                            : [WatchTheme.accentAmber, WatchTheme.accentCoral],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    style: StrokeStyle(lineWidth: 4, lineCap: .round)
                )
                .frame(width: 92, height: 92)
                .rotationEffect(.degrees(-90))

            // Esfera digital interior
            Circle()
                .fill(Color.black)
                .frame(width: 82, height: 82)

            TimelineView(.periodic(from: .now, by: 15)) { context in
                VStack(spacing: 3) {
                    Text(context.date.formatted(.dateTime.hour().minute()))
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    HStack(spacing: 5) {
                        Image(systemName: modeSymbol)
                            .font(.system(size: 9))
                            .foregroundStyle(ble.notificationMode == .normal ? WatchTheme.accentEmerald : WatchTheme.accentCoral)
                        Text("\(ble.telemetry.steps)")
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundStyle(WatchTheme.accentCyan)
                    }
                }
            }
        }
        .frame(width: 118, height: 114)
    }

    private func statusPill(text: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
            Text(text)
        }
        .font(.system(size: 10, weight: .semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(tint.opacity(0.14))
        .foregroundStyle(tint)
        .clipShape(Capsule())
    }
}

// MARK: - Panel Rápido Galaxy Wearable (3x2 Quick Toggles)

struct GalaxyQuickPanelCard: View {
    @ObservedObject var ble: WatchBleCentralManager

    var body: some View {
        let modeActive = ble.notificationMode != .normal
        let flashlightOn = ble.watchSettings.flashlightMode != .off

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Panel Rápido", systemImage: "square.grid.2x2.fill")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Text(ble.notificationMode.title)
                    .font(.caption2.bold())
                    .foregroundStyle(modeActive ? WatchTheme.accentCoral : WatchTheme.accentEmerald)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                quickToggleTile(
                    title: ble.notificationMode.title,
                    icon: ble.notificationMode == .normal ? "bell.badge.fill" : (ble.notificationMode == .mute ? "bell.slash.fill" : "moon.fill"),
                    active: modeActive,
                    tint: modeActive ? WatchTheme.accentCoral : WatchTheme.accentEmerald
                ) {
                    ble.cycleNotificationMode()
                }

                quickToggleTile(
                    title: ble.isRingingWatch ? "Parar alarma" : "Buscar reloj",
                    icon: ble.isRingingWatch ? "speaker.slash.fill" : "bell.and.waves.left.and.right.fill",
                    active: ble.isRingingWatch,
                    tint: WatchTheme.accentCyan
                ) {
                    ble.toggleFindWatch()
                }

                quickToggleTile(
                    title: flashlightOn ? ble.watchSettings.flashlightMode.title : "Linterna",
                    icon: flashlightOn ? "flashlight.on.fill" : "flashlight.off.fill",
                    active: flashlightOn,
                    tint: WatchTheme.accentAmber
                ) {
                    ble.toggleWatchFlashlight()
                }

                quickToggleTile(
                    title: "Cámara",
                    icon: "camera.fill",
                    active: false,
                    tint: WatchTheme.accentPurple
                ) {
                    ble.openRemoteCameraFromPhone()
                }

                quickToggleTile(
                    title: "Medir pulso",
                    icon: "waveform.path.ecg",
                    active: false,
                    tint: WatchTheme.accentCoral
                ) {
                    ble.measureWatchHeartRate()
                }

                quickToggleTile(
                    title: "Limpiar reloj",
                    icon: "sparkles",
                    active: false,
                    tint: WatchTheme.accentEmerald
                ) {
                    ble.clearWatchNotifications()
                }
            }
        }
        .padding(16)
        .background(WatchTheme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay(
            RoundedRectangle(cornerRadius: 24)
                .stroke(WatchTheme.cardStroke, lineWidth: 1)
        )
    }

    private func quickToggleTile(
        title: String,
        icon: String,
        active: Bool = false,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(active ? tint : WatchTheme.cardElevated)
                        .frame(width: 52, height: 52)
                        .overlay(
                            Circle()
                                .stroke(active ? tint.opacity(0.9) : WatchTheme.cardStroke, lineWidth: 1)
                        )
                    Image(systemName: icon)
                        .font(.body.bold())
                        .foregroundStyle(active ? Color.black : tint)
                }
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Fila Agrupada estilo Apple Watch (My Watch)

struct AppleSettingsRow: View {
    let title: String
    let subtitle: String
    let icon: String
    let iconBg: Color
    var trailingText: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9)
                    .fill(iconBg.gradient)
                    .frame(width: 32, height: 32)
                Image(systemName: icon)
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if let trailingText, !trailingText.isEmpty {
                Text(trailingText)
                    .font(.caption2.bold())
                    .foregroundStyle(WatchTheme.accentCyan)
            }

            Image(systemName: "chevron.right")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }
}

// MARK: - Anillos de Actividad Estilo Apple Fitness

struct ActivityRingsView: View {
    let stepsProgress: Double
    let kcalProgress: Double
    let distanceProgress: Double
    let percentText: String

    var body: some View {
        ZStack {
            // Anillo exterior: Pasos
            ringLayer(progress: stepsProgress, size: 112, lineWidth: 11, color: WatchTheme.accentEmerald)
            // Anillo medio: Calorías activas
            ringLayer(progress: kcalProgress, size: 84, lineWidth: 11, color: WatchTheme.accentCoral)
            // Anillo interior: Distancia
            ringLayer(progress: distanceProgress, size: 56, lineWidth: 10, color: WatchTheme.accentCyan)

            Text(percentText)
                .font(.caption.bold())
                .foregroundStyle(.white)
        }
        .frame(width: 120, height: 120)
    }

    private func ringLayer(progress: Double, size: CGFloat, lineWidth: CGFloat, color: Color) -> some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.18), lineWidth: lineWidth)
                .frame(width: size, height: size)
            Circle()
                .trim(from: 0, to: min(1.0, max(0.03, progress)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .frame(width: size, height: size)
                .rotationEffect(.degrees(-90))
        }
    }
}
