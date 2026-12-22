import SwiftUI
import UIKit

@MainActor
struct ContentView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        TabView {
            PlayerView(player: app.player)
                .tabItem { Label(AppStrings.player, systemImage: "play.circle.fill") }
            PlaylistView(player: app.player)
                .tabItem { Label(AppStrings.playlist, systemImage: "music.note.list") }
            DetectorSettingsView(player: app.player)
                .tabItem { Label(AppStrings.detector, systemImage: "waveform") }
        }
        .preferredColorScheme(.dark)
        .tint(PulseStyle.mint)
        .alert(AppStrings.errorTitle, isPresented: Binding(
            get: { app.errorMessage != nil },
            set: { if !$0 { app.errorMessage = nil } }
        )) {
            if app.errorMessage == AppStrings.micDenied {
                Button(AppStrings.systemSettings) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
            Button(AppStrings.done, role: .cancel) {}
        } message: {
            Text(app.errorMessage ?? "")
        }
    }
}

enum PulseStyle {
    static let canvas = Color(red: 0.043, green: 0.063, blue: 0.102)
    static let surface = Color(red: 0.093, green: 0.121, blue: 0.178)
    static let secondary = Color(red: 0.70, green: 0.75, blue: 0.83)
    static let mint = Color(red: 0.384, green: 0.953, blue: 0.82)
    static let indigo = Color(red: 0.514, green: 0.584, blue: 1)
    static let gradient = LinearGradient(
        colors: [indigo, mint], startPoint: .leading, endPoint: .trailing
    )
}

extension View {
    func pulsePanel() -> some View {
        self.padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PulseStyle.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(PulseStyle.canvas)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(PulseStyle.mint.opacity(configuration.isPressed ? 0.72 : 1), in: Capsule())
            .contentShape(Capsule())
    }
}

struct RouteBadge: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let name: String

    var body: some View {
        Label(name, systemImage: "airplayaudio")
            .font(.caption.weight(.semibold))
            .foregroundStyle(PulseStyle.secondary)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(PulseStyle.surface, in: RoundedRectangle(cornerRadius: 16))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(AppStrings.route)
            .accessibilityValue(name)
    }
}

@MainActor
struct MicrophonePanel<Footer: View>: View {
    @EnvironmentObject private var app: AppModel
    let threshold: Double
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        VStack(spacing: 12) {
            Toggle(isOn: Binding(
                get: { app.monitoringEnabled },
                set: { app.setMonitoring($0) }
            )) {
                HStack(spacing: 10) {
                    Image(systemName: app.isListening ? "mic.fill" : "mic.slash.fill")
                        .font(.title3)
                        .foregroundStyle(app.isListening ? PulseStyle.mint : PulseStyle.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(AppStrings.monitoring).font(.headline)
                        Text(app.statusText)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(app.isListening ? PulseStyle.mint : PulseStyle.secondary)
                    }
                }
            }
            .frame(minHeight: 44)
            LiveMeter(threshold: threshold)
            footer()
        }
        .pulsePanel()
    }
}

@MainActor
struct LiveMeter: View {
    @EnvironmentObject private var app: AppModel
    let threshold: Double?

    private var level: String {
        app.isListening && app.levelDB.isFinite ? AppStrings.db(app.levelDB) : AppStrings.noLevel
    }

    private var peak: String {
        app.isListening && app.peakHz.isFinite && app.peakHz > 0 ? AppStrings.hz(app.peakHz) : AppStrings.noPeak
    }

    // Keep the full sensitivity range in view, including the threshold at -80 dB.
    private func fraction(_ db: Double) -> CGFloat {
        CGFloat(min(1, max(0, (db + 90) / 90)))
    }

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(PulseStyle.gradient)
                        .frame(width: proxy.size.width * (app.isListening ? fraction(app.levelDB) : 0))
                    if let threshold {
                        Capsule().fill(.white)
                            .frame(width: 3, height: 16)
                            .offset(x: max(0, proxy.size.width - 3) * fraction(threshold))
                    }
                }
                .frame(height: 8)
            }
            .frame(height: 8)
            .padding(.vertical, 4)
            HStack {
                Text(level)
                    .accessibilityLabel(AppStrings.level)
                    .accessibilityValue(level)
                Spacer()
                Text(peak)
                    .accessibilityLabel(AppStrings.peak)
                    .accessibilityValue(peak)
            }
            .font(.caption.weight(.medium).monospacedDigit())
            .foregroundStyle(PulseStyle.secondary)
        }
    }
}
