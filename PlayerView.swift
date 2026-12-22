import SwiftUI

@MainActor
struct PlayerView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject var player: AudioPlayerService

    var body: some View {
        GeometryReader { bounds in
            ScrollView {
                VStack(spacing: 16) {
                    header
                    RecordArtwork(progress: player.duration > 0 ? player.elapsed / player.duration : 0)
                        .frame(height: min(310, max(94, bounds.size.height - 522)))
                    if let track = player.currentTrack {
                        VStack(spacing: 12) {
                            VStack(spacing: 4) {
                                Text(player.isPlaying ? AppStrings.nowPlaying :
                                        (player.elapsed > 0 ? AppStrings.paused : AppStrings.ready))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(PulseStyle.mint)
                                Text(track.title)
                                    .font(.title2.bold())
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            TrackScrubber(player: player).id(track.id)
                            transport
                        }
                    } else {
                        VStack(spacing: 12) {
                            Text(AppStrings.firstTrack)
                                .font(.title2.bold())
                                .accessibilityAddTraits(.isHeader)
                            Text(AppStrings.welcome)
                                .foregroundStyle(PulseStyle.secondary)
                                .font(.subheadline)
                            ImportAudioButton(player: player)
                        }
                        .multilineTextAlignment(.center)
                    }
                    MicrophonePanel(threshold: app.settings.effectiveThreshold(isPlaying: player.isPlaying)) {
                        PulseLegend(count: app.pulseCount)
                    }
                }
                .frame(maxWidth: 550)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, minHeight: bounds.size.height)
            }
        }
        .background(PulseStyle.canvas.ignoresSafeArea())
    }

    private var header: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Text(AppStrings.brand)
                .font(.system(.largeTitle, design: .rounded).weight(.bold))
                .layoutPriority(1)
                .accessibilityAddTraits(.isHeader)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            RouteBadge(name: app.routeName)
        }
    }

    private var transport: some View {
        HStack(spacing: 20) {
            Button { player.previous() } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 27))
                    .frame(width: 56, height: 56)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(AppStrings.previous)
            Button { player.toggle() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .offset(x: player.isPlaying ? 0 : 2)
                    .foregroundStyle(PulseStyle.canvas)
                    .frame(width: 76, height: 76)
                    .background(PulseStyle.mint, in: Circle())
                    .shadow(color: PulseStyle.mint.opacity(0.17), radius: 14)
            }
            .accessibilityLabel(player.isPlaying ? AppStrings.pause : AppStrings.play)
            Button { player.next() } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 27))
                    .frame(width: 56, height: 56)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(AppStrings.next)
        }
        .buttonStyle(.plain)
    }
}

@MainActor
private struct TrackScrubber: View {
    @ObservedObject var player: AudioPlayerService
    @State private var preview: Double?

    private var time: Double {
        max(0, min(player.duration, preview ?? player.elapsed))
    }

    var body: some View {
        VStack(spacing: 0) {
            Slider(value: Binding(
                get: { time },
                set: { value in
                    if preview != nil { preview = value }
                    else { player.seek(to: value) }
                }
            ), in: 0...max(player.duration, 0.01), onEditingChanged: { active in
                if active {
                    preview = time
                } else if let destination = preview {
                    preview = nil
                    player.seek(to: destination)
                }
            })
            .disabled(player.duration <= 0)
            .accessibilityLabel(AppStrings.position)
            .accessibilityValue(AppStrings.time(time))

            HStack {
                Text(AppStrings.time(time))
                Spacer()
                Text(AppStrings.time(player.duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(PulseStyle.secondary)
        }
    }
}

// Original record motif. The outer groove follows playback progress.
private struct RecordArtwork: View {
    let progress: Double

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [PulseStyle.indigo.opacity(0.25), PulseStyle.surface],
                                         center: .center, startRadius: 0, endRadius: size * 0.48))
                    .shadow(color: PulseStyle.indigo.opacity(0.14), radius: size * 0.18)
                ForEach(0..<6, id: \.self) { index in
                    Circle()
                        .stroke(Color.white.opacity(0.065), lineWidth: 1)
                        .padding(CGFloat(index) * size * 0.033)
                }
                Circle()
                    .trim(from: 0, to: CGFloat(min(1, max(0, progress))))
                    .stroke(PulseStyle.gradient, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                HStack(spacing: size * 0.029) {
                    let heights: [CGFloat] = [0.08, 0.18, 0.3, 0.17, 0.46, 0.26, 0.35, 0.15, 0.08]
                    ForEach(heights.indices, id: \.self) { index in
                        Capsule().frame(width: size * 0.035, height: size * heights[index])
                    }
                }
                .foregroundStyle(PulseStyle.gradient)
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }
}

struct PulseLegend: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let count: Int

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 6))
            : AnyLayout(HStackLayout(spacing: 4))
        if count >= 4 {
            Text(AppStrings.tooMany)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)
                .frame(minHeight: 48)
        } else {
            layout {
                hint(1, AppStrings.playPause)
                hint(2, AppStrings.next)
                hint(3, AppStrings.previous)
            }
        }
    }

    private func hint(_ number: Int, _ command: String) -> some View {
        let active = number == count
        return VStack(spacing: 3) {
            Text(AppStrings.pulses(number)).font(.caption.weight(.semibold))
            Text(command).font(.caption)
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(active ? PulseStyle.canvas : PulseStyle.secondary)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(active ? PulseStyle.mint : PulseStyle.canvas.opacity(0.5),
                    in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
