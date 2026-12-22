import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct PlaylistView: View {
    @ObservedObject var player: AudioPlayerService
    @State private var editMode: EditMode = .inactive

    var body: some View {
        List {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(AppStrings.playlist)
                            .font(.largeTitle.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text(AppStrings.trackCount(player.tracks.count))
                            .foregroundStyle(PulseStyle.secondary)
                            .font(.subheadline)
                    }
                    Spacer()
                    if !player.tracks.isEmpty {
                        Button {
                            withAnimation {
                                editMode = editMode.isEditing ? .inactive : .active
                            }
                        } label: {
                            Text(editMode.isEditing ? AppStrings.done : AppStrings.edit)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .font(.headline)
                        .buttonStyle(.borderless)
                    }
                }
                if !editMode.isEditing {
                    ImportAudioButton(player: player)
                }
                if !player.tracks.isEmpty {
                    Text(editMode.isEditing ? AppStrings.deleteHint : AppStrings.libraryHint)
                        .font(.footnote)
                        .foregroundStyle(PulseStyle.secondary)
                }
            }
            .listRowInsets(EdgeInsets(top: 18, leading: 20, bottom: 14, trailing: 20))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            if player.tracks.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 48))
                        .foregroundStyle(PulseStyle.gradient)
                        .accessibilityHidden(true)
                    Text(AppStrings.emptyLibrary).font(.title2.bold())
                    Text(AppStrings.libraryHelp)
                        .foregroundStyle(PulseStyle.secondary)
                    Text(AppStrings.formats)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(PulseStyle.mint)
                }
                .multilineTextAlignment(.center)
                .padding(.vertical, 32)
                .frame(maxWidth: .infinity)
                .pulsePanel()
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else {
                ForEach(player.tracks) { track in
                    let selected = track.id == player.currentTrack?.id
                    trackRow(track, selected: selected)
                        .listRowBackground(selected ? PulseStyle.mint.opacity(0.09) : Color.clear)
                        .listRowSeparatorTint(Color.white.opacity(0.12))
                }
                .onMove { offsets, index in player.move(from: offsets, to: index) }
                .onDelete { offsets in
                    if offsets.count == player.tracks.count { editMode = .inactive }
                    player.delete(at: offsets)
                }
            }
        }
        .environment(\.editMode, $editMode)
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(PulseStyle.canvas.ignoresSafeArea())
    }

    private func trackRow(_ track: Track, selected: Bool) -> some View {
        Button {
            if !editMode.isEditing { player.play(track) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? (player.isPlaying ? "speaker.wave.2.fill" : "pause.fill") : "music.note")
                    .font(.body.weight(.semibold))
                    .frame(width: 38, height: 38)
                    .background(PulseStyle.surface, in: RoundedRectangle(cornerRadius: 11))
                    .foregroundStyle(selected ? PulseStyle.mint : PulseStyle.secondary)
                Text(track.title)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .font(.body.weight(.medium))
                    .foregroundStyle(selected ? PulseStyle.mint : Color.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !editMode.isEditing {
                    Text(AppStrings.time(track.duration))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(PulseStyle.secondary)
                }
            }
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!editMode.isEditing)
        .accessibilityLabel(track.title)
        .accessibilityValue(AppStrings.time(track.duration))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

@MainActor
struct ImportAudioButton: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var player: AudioPlayerService
    @State private var showImporter = false

    private static let allowedTypes = ["mp3", "m4a", "wav", "aac", "flac"].compactMap {
        UTType(filenameExtension: $0)
    }

    var body: some View {
        Button {
            showImporter = true
        } label: {
            if player.isImporting {
                HStack {
                    ProgressView().tint(PulseStyle.canvas)
                    Text(AppStrings.importing)
                }
            } else {
                Label(AppStrings.importAudio, systemImage: "plus.circle.fill")
            }
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(player.isImporting)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: Self.allowedTypes,
                      allowsMultipleSelection: true) { result in
            Task { @MainActor in
                switch result {
                case .success(let urls):
                    player.importFiles(urls)
                case .failure(let error):
                    if (error as? CocoaError)?.code != .userCancelled {
                        app.reportError(error.localizedDescription)
                    }
                }
            }
        }
    }
}
