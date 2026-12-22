import AVFoundation
import MediaPlayer
import SwiftUI

@MainActor
final class AudioPlayerService: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var tracks: [Track] = []
    @Published private(set) var currentTrack: Track?
    @Published private(set) var isPlaying = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var isImporting = false
    var duration: TimeInterval { currentTrack?.duration ?? 0 }

    var preparePlayback: (() throws -> Void)?
    var onError: ((String) -> Void)?
    var onPlayingChanged: ((Bool) -> Void)?
    var onUserTransport: (() -> Void)?

    private let store = PlaylistStore(directory: .documentsDirectory)
    private var indexLoaded = false
    private var player: AVAudioPlayer?
    private var progress: Task<Void, Never>?
    private var remoteTargets: [(MPRemoteCommand, Any)] = []
    private var hasPlayed = false
    private var currentIndex: Int? {
        tracks.firstIndex { $0.id == currentTrack?.id }
    }

    override init() {
        super.init()
        registerRemoteControls()
        loadPlaylist()
    }

    deinit {
        progress?.cancel()
        for (command, target) in remoteTargets { command.removeTarget(target) }
    }

    // MARK: - Library

    private func loadPlaylist() {
        do {
            tracks = try store.load()
            currentTrack = tracks.first
            indexLoaded = true
        } catch {
            // Let the owner install its error callback. Never overwrite an unreadable index.
            Task { [weak self] in self?.onError?(AppStrings.playlistReadError) }
        }
        syncNowPlaying()
    }

    func importFiles(_ urls: [URL]) {
        guard !urls.isEmpty, !isImporting else { return }
        if !indexLoaded { loadPlaylist() }
        guard indexLoaded else { return }
        isImporting = true
        let storage = store
        Task {
            defer { isImporting = false }
            let staged = await Task.detached(priority: .userInitiated) {
                urls.compactMap { url in
                    autoreleasepool { Self.importOne(url, into: storage) }
                }
            }.value
            if !staged.isEmpty {
                // Merge with any playlist edits made during the copy.
                guard commit(tracks + staged) else {
                    for track in staged { try? storage.removeAudio(for: track) }
                    return
                }
                if currentTrack == nil { currentTrack = tracks.first }
                syncNowPlaying()
            }
            let failed = urls.count - staged.count
            if failed > 0 { onError?(AppStrings.importFailed(failed)) }
        }
    }

    private nonisolated static func importOne(_ url: URL, into store: PlaylistStore) -> Track? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var track: Track?
        // Coordinate provider downloads off the main actor, inside the security scope.
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: url, options: [], error: nil) { readable in
            track = try? store.stageAudio(from: readable) { copy in
                try AVAudioPlayer(contentsOf: copy).duration
            }
        }
        return track
    }

    func move(from offsets: IndexSet, to destination: Int) {
        var edited = tracks
        edited.move(fromOffsets: offsets, toOffset: destination)
        if commit(edited) { syncNowPlaying() }
    }

    func delete(at offsets: IndexSet) {
        guard !offsets.isEmpty, offsets.allSatisfy({ tracks.indices.contains($0) }) else { return }
        let removed = offsets.map { tracks[$0] }
        let index = currentIndex
        var edited = tracks
        edited.remove(atOffsets: offsets)
        guard commit(edited) else { return }

        if let index, offsets.contains(index) {
            onUserTransport?()
            let continuePlaying = isPlaying
            discardPlayer()
            elapsed = 0
            let successor = index - offsets.filter { $0 < index }.count
            currentTrack = edited.isEmpty ? nil : edited[successor % edited.count]
            setPlaying(false)
            if continuePlaying { resume() }
        } else {
            syncNowPlaying()
        }

        var failed = false
        for track in removed {
            do { try store.removeAudio(for: track) } catch { failed = true }
        }
        if failed { onError?(AppStrings.audioDeleteError) }
    }

    private func commit(_ edited: [Track]) -> Bool {
        do {
            try store.save(edited)
            tracks = edited
            return true
        } catch {
            onError?(AppStrings.playlistWriteError)
            return false
        }
    }

    // MARK: - Transport

    func play(_ track: Track) {
        guard let index = tracks.firstIndex(where: { $0.id == track.id }) else { return }
        onUserTransport?()
        start(at: index, explicitSelection: true)
    }

    func toggle() {
        onUserTransport?()
        if isPlaying { pause() } else { resume() }
    }

    func next() {
        onUserTransport?()
        advance(by: 1)
    }

    func previous() {
        onUserTransport?()
        advance(by: -1)
    }

    func seek(to seconds: TimeInterval) {
        guard seconds.isFinite, duration > 0 else { return }
        onUserTransport?()
        elapsed = min(max(seconds, 0), duration)
        if isPlaying && elapsed == duration {
            advance(by: 1)
        } else {
            player?.currentTime = elapsed
            syncNowPlaying()
        }
    }

    // Session-driven pauses and resumes do not cancel interruption recovery.
    func pause() {
        guard isPlaying else { return }
        player?.pause()
        if let player { elapsed = player.currentTime }
        setPlaying(false)
    }

    func resume() {
        guard !isPlaying, let index = currentIndex else { return }
        start(at: index, restorePosition: true)
    }

    func resetAfterMediaServicesReset() {
        player = nil
        setPlaying(false)
    }

    private func advance(by step: Int) {
        guard let index = currentIndex else { return }
        start(at: (index + step + tracks.count) % tracks.count, step: step)
    }

    private func start(at index: Int, step: Int = 1, restorePosition: Bool = false,
                       explicitSelection: Bool = false) {
        do {
            try preparePlayback?()
        } catch {
            if player?.isPlaying != true { setPlaying(false) }
            onError?(AppStrings.playbackFailed)
            return
        }

        // Bound the search to one pass, even when every copy is missing.
        for offset in 0..<(explicitSelection ? 1 : tracks.count) {
            let track = tracks[(index + offset * step + tracks.count) % tracks.count]
            guard let url = try? store.audioURL(for: track),
                  let candidate = try? AVAudioPlayer(contentsOf: url),
                  candidate.prepareToPlay() else { continue }
            let position = restorePosition && offset == 0 && elapsed < track.duration ? elapsed : 0
            candidate.currentTime = position
            candidate.delegate = self
            discardPlayer()
            currentTrack = track
            elapsed = position
            player = candidate
            let started = candidate.play()
            setPlaying(started)
            if !started { onError?(AppStrings.playbackFailed) }
            return
        }
        if player?.isPlaying != true { setPlaying(false) }
        onError?(explicitSelection ? AppStrings.trackUnavailable : AppStrings.noPlayableTracks)
    }

    private func discardPlayer() {
        player?.delegate = nil
        player?.stop()
        player = nil
    }

    private func setPlaying(_ playing: Bool) {
        let changed = playing != isPlaying
        if changed {
            isPlaying = playing
            progress?.cancel()
            if playing {
                hasPlayed = true
                progress = Task { [weak self] in
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                        guard let self, let player = self.player else { return }
                        self.elapsed = player.currentTime
                    }
                }
            }
        }
        syncNowPlaying()
        if changed { onPlayingChanged?(playing) }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        finish(player, succeeded: flag)
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        finish(player, succeeded: false)
    }

    private nonisolated func finish(_ sender: AVAudioPlayer, succeeded: Bool) {
        let id = ObjectIdentifier(sender)
        Task { @MainActor [weak self] in
            guard let self, let active = self.player, ObjectIdentifier(active) == id, self.isPlaying else { return }
            if succeeded {
                advance(by: 1)
            } else {
                discardPlayer()
                setPlaying(false)
                onError?(AppStrings.trackUnavailable)
            }
        }
    }

    // MARK: - Lock screen and headset controls

    private func registerRemoteControls() {
        let center = MPRemoteCommandCenter.shared()
        bind(center.playCommand) {
            $0.onUserTransport?()
            $0.resume()
        }
        bind(center.pauseCommand) {
            $0.onUserTransport?()
            $0.pause()
        }
        bind(center.togglePlayPauseCommand) { $0.toggle() }
        bind(center.nextTrackCommand) { $0.next() }
        bind(center.previousTrackCommand) { $0.previous() }
        let seek = center.changePlaybackPositionCommand
        let target = seek.addTarget { @Sendable [weak self] event in
            guard let self, let change = event as? MPChangePlaybackPositionCommandEvent
            else { return .commandFailed }
            let time = change.positionTime
            Task { @MainActor in self.seek(to: time) }
            return .success
        }
        remoteTargets.append((seek, target))
    }

    private func bind(_ command: MPRemoteCommand,
                      action: @escaping @MainActor @Sendable (AudioPlayerService) -> Void) {
        let target = command.addTarget { @Sendable [weak self] _ in
            guard let self else { return .noSuchContent }
            Task { @MainActor in action(self) }
            return .success
        }
        remoteTargets.append((command, target))
    }

    private func syncNowPlaying() {
        let center = MPRemoteCommandCenter.shared()
        // A remote pause during a system interruption cancels automatic resume.
        for (command, _) in remoteTargets { command.isEnabled = !tracks.isEmpty }
        center.playCommand.isEnabled = !isPlaying && !tracks.isEmpty

        guard hasPlayed else { return }
        let info = MPNowPlayingInfoCenter.default()
        guard let currentTrack, let index = currentIndex else {
            info.nowPlayingInfo = nil
            hasPlayed = false
            return
        }
        info.nowPlayingInfo = [
            MPMediaItemPropertyTitle: currentTrack.title,
            MPMediaItemPropertyPlaybackDuration: currentTrack.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyPlaybackQueueIndex: index,
            MPNowPlayingInfoPropertyPlaybackQueueCount: tracks.count
        ]
    }
}
