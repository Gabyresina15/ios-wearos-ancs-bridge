import SwiftUI
import UIKit

enum WatchTheme {
    static let bgObsidian = Color(red: 0.035, green: 0.04, blue: 0.055)
    static let titaniumRing = Color(red: 0.12, green: 0.135, blue: 0.165)
    static let cardSurface = Color(red: 0.07, green: 0.08, blue: 0.105)
    static let cardElevated = Color(red: 0.105, green: 0.12, blue: 0.155)
    static let cardStroke = Color.white.opacity(0.08)

    static let accentCyan = Color(red: 0.13, green: 0.83, blue: 0.93)
    static let accentEmerald = Color(red: 0.06, green: 0.72, blue: 0.50)
    static let accentTeal = Color(red: 0.08, green: 0.72, blue: 0.65)
    static let accentCoral = Color(red: 0.96, green: 0.25, blue: 0.37)
    static let accentAmber = Color(red: 0.96, green: 0.62, blue: 0.04)
    static let accentPurple = Color(red: 0.66, green: 0.33, blue: 0.97)
    static let accentIndigo = Color(red: 0.38, green: 0.40, blue: 0.95)
    static let silverText = Color(red: 0.96, green: 0.97, blue: 0.98)

    static let brushedSilverGradient = LinearGradient(
        colors: [Color.white, Color(red: 0.66, green: 0.69, blue: 0.74)],
        startPoint: .top,
        endPoint: .bottom
    )

    static let glassRimGradient = LinearGradient(
        colors: [
            Color.white.opacity(0.16),
            accentCyan.opacity(0.10),
            Color.white.opacity(0.03)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

@MainActor
enum ChronoHaptics {
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

struct ChronographBackdrop: View {
    var body: some View {
        ZStack(alignment: .top) {
            WatchTheme.bgObsidian
            RadialGradient(
                colors: [
                    WatchTheme.accentCyan.opacity(0.09),
                    WatchTheme.accentEmerald.opacity(0.04),
                    Color.clear
                ],
                center: .top,
                startRadius: 20,
                endRadius: 380
            )
        }
        .ignoresSafeArea()
    }
}

extension View {
    func chronographCard(cornerRadius: CGFloat = 26, highlight: Color? = nil) -> some View {
        self
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 0.09, green: 0.105, blue: 0.135),
                        WatchTheme.cardSurface
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        highlight != nil
                            ? LinearGradient(
                                colors: [highlight!.opacity(0.55), WatchTheme.cardStroke],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            : WatchTheme.glassRimGradient,
                        lineWidth: 1
                    )
            )
    }
}

// MARK: - Nodo Radar Luminoso (Emblema 2 en punto)

struct RadarHaloNode: View {
    let isConnected: Bool
    var size: CGFloat = 14
    @State private var pulse = false

    private var nodeColor: Color {
        isConnected ? WatchTheme.accentEmerald : WatchTheme.accentAmber
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(nodeColor.opacity(pulse ? 0.35 : 0.72), lineWidth: 1.2)
                .frame(width: size, height: size)
                .scaleEffect(pulse ? 1.18 : 0.94)

            Circle()
                .fill(nodeColor)
                .frame(width: size * 0.48, height: size * 0.48)
                .shadow(color: nodeColor.opacity(0.8), radius: 4)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}

// MARK: - Hero Card Cronógrafo Titanio (136pt Bezel + 3 Arcos Luminosos)

struct WatchBezelHeroCard: View {
    @ObservedObject var ble: WatchBleCentralManager

    private var batteryFraction: Double {
        let bat = max(0, min(100, ble.telemetry.bat))
        return bat > 0 ? Double(bat) / 100.0 : 0.12
    }

    private var stepFraction: Double {
        let goal = max(1000, ble.watchSettings.dailyStepGoal)
        return min(1.0, max(0.08, Double(ble.telemetry.steps) / Double(goal)))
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
                chronographWatchDial

                VStack(alignment: .leading, spacing: 7) {
                    Text(ble.watchName)
                        .font(.title3.bold())
                        .foregroundStyle(WatchTheme.brushedSilverGradient)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        RadarHaloNode(isConnected: ble.isConnected, size: 11)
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
                            tint: WatchTheme.accentTeal
                        )
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Image(systemName: ble.telemetry.chg ? "bolt.batteryblock.fill" : "battery.100")
                                .foregroundStyle(ble.telemetry.bat > 20 ? WatchTheme.accentEmerald : WatchTheme.accentCoral)
                            Text(ble.telemetry.bat > 0 ? "\(ble.telemetry.bat)%" : "--%")
                                .font(.subheadline.bold())
                                .foregroundStyle(.white)
                            Text(ble.telemetry.chg ? "Cargando" : "Batería reloj")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(value: Double(max(0, min(100, ble.telemetry.bat))), total: 100)
                            .tint(ble.telemetry.bat > 20 ? WatchTheme.accentEmerald : WatchTheme.accentCoral)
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
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    ChronoHaptics.tap()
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
                            colors: [WatchTheme.accentCyan.opacity(0.28), WatchTheme.accentEmerald.opacity(0.28)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(WatchTheme.accentCyan.opacity(0.55), lineWidth: 1)
                    )
                }
            }
        }
        .padding(18)
        .chronographCard(cornerRadius: 26)
    }

    private var chronographWatchDial: some View {
        ZStack {
            // Botones laterales tipo cronógrafo Galaxy Watch Classic
            VStack(spacing: 34) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.white.opacity(0.24))
                    .frame(width: 5, height: 15)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.white.opacity(0.24))
                    .frame(width: 5, height: 15)
            }
            .offset(x: 68)

            // Anillo exterior mecanizado en titanio oscuro
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.14, green: 0.155, blue: 0.19), Color(red: 0.055, green: 0.06, blue: 0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 136, height: 136)
                .overlay(
                    Circle().stroke(WatchTheme.glassRimGradient, lineWidth: 1.5)
                )

            // Pista del bisel oscuro
            Circle()
                .stroke(WatchTheme.titaniumRing, lineWidth: 7)
                .frame(width: 122, height: 122)

            // 12 marcas grabadas de 30 grados
            ForEach(0..<12, id: \.self) { idx in
                Rectangle()
                    .fill(idx % 3 == 0 ? Color.white.opacity(0.42) : Color.white.opacity(0.18))
                    .frame(width: idx % 3 == 0 ? 1.8 : 1.0, height: idx % 3 == 0 ? 7 : 4.5)
                    .offset(y: -61)
                    .rotationEffect(.degrees(Double(idx) * 30))
            }

            // Arco 1 (Arriba Izquierda): Cian Cielo luminoso
            Circle()
                .trim(from: 0.54, to: 0.67)
                .stroke(WatchTheme.accentCyan, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .frame(width: 122, height: 122)
                .shadow(color: WatchTheme.accentCyan.opacity(0.65), radius: 5)

            // Arco 2 (Arriba Derecha): Esmeralda (proporcional a batería del reloj)
            Circle()
                .trim(from: 0.80, to: 0.80 + (0.14 * batteryFraction))
                .stroke(
                    ble.isConnected ? WatchTheme.accentEmerald : WatchTheme.accentAmber,
                    style: StrokeStyle(lineWidth: 3.5, lineCap: .round)
                )
                .frame(width: 122, height: 122)
                .shadow(color: (ble.isConnected ? WatchTheme.accentEmerald : WatchTheme.accentAmber).opacity(0.65), radius: 5)

            // Arco 3 (Inferior): Turquesa Aqua (progreso hacia meta diaria)
            Circle()
                .trim(from: 0.19, to: 0.19 + (0.14 * stepFraction))
                .stroke(WatchTheme.accentTeal, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .frame(width: 122, height: 122)
                .shadow(color: WatchTheme.accentTeal.opacity(0.55), radius: 4)

            // Anillo interior empotrado
            Circle()
                .fill(Color(red: 0.04, green: 0.045, blue: 0.06))
                .frame(width: 102, height: 102)
                .overlay(
                    Circle().stroke(Color.white.opacity(0.08), lineWidth: 1)
                )

            // Nodo radar luminoso a las 2 en punto (idéntico al emblema de referencia)
            RadarHaloNode(isConnected: ble.isConnected, size: 13)
                .offset(x: 27, y: -25)

            TimelineView(.periodic(from: .now, by: 15)) { context in
                VStack(spacing: 3) {
                    Image(systemName: "apple.logo")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(WatchTheme.brushedSilverGradient)

                    Text(context.date.formatted(.dateTime.hour().minute()))
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(WatchTheme.brushedSilverGradient)

                    HStack(spacing: 5) {
                        Image(systemName: modeSymbol)
                            .font(.system(size: 9))
                            .foregroundStyle(ble.notificationMode == .normal ? WatchTheme.accentEmerald : WatchTheme.accentCoral)
                        Text(ble.telemetry.hr > 0 ? "\(ble.telemetry.hr) BPM" : "\(ble.telemetry.steps)")
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundStyle(WatchTheme.accentCyan)
                    }
                }
            }
        }
        .frame(width: 142, height: 138)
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
        .overlay(Capsule().stroke(tint.opacity(0.28), lineWidth: 0.7))
    }
}

// MARK: - Panel Rápido Titanio (3x2 Pucks Circulares con Halo)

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
                    ChronoHaptics.tap()
                    ble.cycleNotificationMode()
                }

                quickToggleTile(
                    title: ble.isRingingWatch ? "Parar alarma" : "Buscar reloj",
                    icon: ble.isRingingWatch ? "speaker.slash.fill" : "dot.radiowaves.left.and.right",
                    active: ble.isRingingWatch,
                    tint: WatchTheme.accentCyan
                ) {
                    ChronoHaptics.tap()
                    ble.toggleFindWatch()
                }

                quickToggleTile(
                    title: flashlightOn ? ble.watchSettings.flashlightMode.title : "Linterna",
                    icon: flashlightOn ? "flashlight.on.fill" : "flashlight.off.fill",
                    active: flashlightOn,
                    tint: WatchTheme.accentAmber
                ) {
                    ChronoHaptics.tap()
                    ble.toggleWatchFlashlight()
                }

                quickToggleTile(
                    title: "Cámara",
                    icon: "camera.aperture",
                    active: false,
                    tint: WatchTheme.accentCyan
                ) {
                    ChronoHaptics.tap()
                    ble.openRemoteCameraFromPhone()
                }

                quickToggleTile(
                    title: "Medir pulso",
                    icon: "waveform.path.ecg",
                    active: false,
                    tint: WatchTheme.accentCoral
                ) {
                    ChronoHaptics.tap()
                    ble.measureWatchHeartRate()
                }

                quickToggleTile(
                    title: "Limpiar reloj",
                    icon: "sparkles",
                    active: false,
                    tint: WatchTheme.accentEmerald
                ) {
                    ChronoHaptics.tap()
                    ble.clearWatchNotifications()
                }
            }
        }
        .padding(16)
        .chronographCard(cornerRadius: 24)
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
                    if active {
                        Circle()
                            .stroke(tint.opacity(0.45), lineWidth: 2)
                            .frame(width: 60, height: 60)
                    }
                    Circle()
                        .fill(
                            active
                                ? LinearGradient(colors: [tint, tint.opacity(0.8)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                : LinearGradient(colors: [Color(red: 0.125, green: 0.14, blue: 0.18), Color(red: 0.075, green: 0.085, blue: 0.11)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                        .frame(width: 54, height: 54)
                        .overlay(
                            Circle()
                                .strokeBorder(active ? tint : Color.white.opacity(0.11), lineWidth: 1)
                        )
                        .shadow(color: active ? tint.opacity(0.45) : .clear, radius: 6)

                    Image(systemName: icon)
                        .font(.body.bold())
                        .foregroundStyle(active ? Color.black : tint)
                }
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(active ? tint : .white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Fila Agrupada con Insignia Joya en Titanio Oscuro

struct AppleSettingsRow: View {
    let title: String
    let subtitle: String
    let icon: String
    let iconBg: Color
    var trailingText: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: [iconBg.opacity(0.26), Color(red: 0.09, green: 0.105, blue: 0.14)],
                            center: .topLeading,
                            startRadius: 2,
                            endRadius: 34
                        )
                    )
                    .frame(width: 34, height: 34)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(iconBg.opacity(0.45), lineWidth: 1)
                    )
                Image(systemName: icon)
                    .font(.subheadline.bold())
                    .foregroundStyle(iconBg)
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
        .padding(.vertical, 7)
    }
}

// MARK: - Anillos Cronógrafo de Actividad (3 Arcos Concéntricos)

struct ActivityRingsView: View {
    let stepsProgress: Double
    let kcalProgress: Double
    let distanceProgress: Double
    let percentText: String

    var body: some View {
        ZStack {
            ForEach(0..<12, id: \.self) { idx in
                Rectangle()
                    .fill(Color.white.opacity(idx % 3 == 0 ? 0.25 : 0.1))
                    .frame(width: 1, height: 4)
                    .offset(y: -60)
                    .rotationEffect(.degrees(Double(idx) * 30))
            }

            ringLayer(progress: stepsProgress, size: 112, lineWidth: 10.5, color: WatchTheme.accentEmerald)
            ringLayer(progress: distanceProgress, size: 84, lineWidth: 10.5, color: WatchTheme.accentCyan)
            ringLayer(progress: kcalProgress, size: 58, lineWidth: 9.5, color: WatchTheme.accentCoral)

            Text(percentText)
                .font(.caption.bold())
                .foregroundStyle(WatchTheme.brushedSilverGradient)
        }
        .frame(width: 124, height: 124)
    }

    private func ringLayer(progress: Double, size: CGFloat, lineWidth: CGFloat, color: Color) -> some View {
        ZStack {
            Circle()
                .stroke(WatchTheme.titaniumRing, lineWidth: lineWidth)
                .frame(width: size, height: size)
            Circle()
                .trim(from: 0, to: min(1.0, max(0.03, progress)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .frame(width: size, height: size)
                .rotationEffect(.degrees(-90))
                .shadow(color: color.opacity(0.45), radius: 4)
        }
    }
}
