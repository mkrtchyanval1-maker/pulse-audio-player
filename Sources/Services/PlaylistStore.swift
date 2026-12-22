import Foundation

/// The caller serializes playlist edits. Staging a file doesn't mutate the index.
struct PlaylistStore: Sendable {
    enum StoreError: Error {
        case invalidTrack, unsupportedFile, invalidDuration
    }

    private static let extensions: Set<String> = ["mp3", "m4a", "wav", "aac", "flac"]
    private let audioDirectory: URL
    private let indexURL: URL

    init(directory: URL) {
        audioDirectory = directory.appending(component: "Audio", directoryHint: .isDirectory)
        indexURL = directory.appending(component: "playlist.json")
    }

    func load() throws -> [Track] {
        let data: Data
        do {
            data = try Data(contentsOf: indexURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return []
        }
        let tracks = try JSONDecoder().decode([Track].self, from: data)
        try validate(tracks)
        // A missing copy mustn't prevent loading or deleting the rest of the queue.
        return tracks
    }

    func save(_ tracks: [Track]) throws {
        try validate(tracks)
        let data = try JSONEncoder().encode(tracks)
        try data.write(to: indexURL, options: .atomic)
    }

    /// Probe the durable local copy while it's still possible to roll back the import.
    func stageAudio(from source: URL, duration: (URL) throws -> TimeInterval) throws -> Track {
        let ext = source.pathExtension.lowercased()
        guard source.isFileURL, Self.extensions.contains(ext),
              try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        else { throw StoreError.unsupportedFile }

        let id = UUID()
        let name = "\(id.uuidString).\(ext)"
        let url = audioDirectory.appending(component: name)
        let manager = FileManager.default
        try manager.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
        guard !manager.fileExists(atPath: url.path) else { throw StoreError.invalidTrack }
        do {
            try manager.copyItem(at: source, to: url)
            #if os(iOS)
            // The next track must be openable after the screen locks.
            try manager.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                      ofItemAtPath: url.path(percentEncoded: false))
            #endif
            let seconds = try duration(url)
            guard seconds.isFinite, seconds > 0 else { throw StoreError.invalidDuration }
            let title = source.deletingPathExtension().lastPathComponent
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return Track(id: id, title: title.isEmpty ? source.lastPathComponent : title,
                         fileName: name, duration: seconds)
        } catch {
            try? manager.removeItem(at: url)
            throw error
        }
    }

    func audioURL(for track: Track) throws -> URL {
        let ext = String(track.fileName.split(separator: ".").last ?? "")
        // Enforce the exact generated component before any read or removal.
        guard Self.extensions.contains(ext), track.fileName == "\(track.id.uuidString).\(ext)"
        else { throw StoreError.invalidTrack }
        return audioDirectory.appending(component: track.fileName)
    }

    func removeAudio(for track: Track) throws {
        let url = try audioURL(for: track)
        do {
            guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
            else { throw StoreError.unsupportedFile }
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return
        }
    }

    private func validate(_ tracks: [Track]) throws {
        var ids = Set<UUID>()
        for track in tracks {
            _ = try audioURL(for: track)
            guard ids.insert(track.id).inserted, !track.title.isEmpty,
                  track.duration.isFinite, track.duration > 0
            else { throw StoreError.invalidTrack }
        }
    }
}
