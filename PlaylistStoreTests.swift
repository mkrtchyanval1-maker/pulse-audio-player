import Foundation
import XCTest
@testable import PulseCore

final class PlaylistStoreTests: XCTestCase {
    private func withStore(_ test: (PlaylistStore, URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try test(PlaylistStore(directory: folder), folder)
    }

    func testOrderedRoundTripAndIndependentCopies() throws {
        try withStore { store, folder in
            XCTAssertEqual(try store.load(), [])
            let source = folder.appending(component: "Café mix.MP3")
            let bytes = Data([1, 2, 3])
            try bytes.write(to: source)
            let first = try store.stageAudio(from: source) { _ in 31.75 }
            let second = try store.stageAudio(from: source) { _ in 22.5 }
            XCTAssertEqual(first.title, "Café mix")
            XCTAssertEqual(first.fileName, "\(first.id.uuidString).mp3")
            XCTAssertNotEqual(first.id, second.id)
            XCTAssertEqual(try store.audioURL(for: first).deletingLastPathComponent().lastPathComponent, "Audio")
            try store.save([first, second])
            try store.save([second, first])
            let index = try Data(contentsOf: folder.appending(component: "playlist.json"))
            let records = try XCTUnwrap(JSONSerialization.jsonObject(with: index) as? [[String: Any]])
            XCTAssertEqual(Set(try XCTUnwrap(records.first).keys), ["id", "title", "fileName", "duration"])
            XCTAssertEqual(try PlaylistStore(directory: folder).load(), [second, first])

            try store.removeAudio(for: first)
            XCTAssertThrowsError(try Data(contentsOf: store.audioURL(for: first)))
            XCTAssertNoThrow(try store.removeAudio(for: first))
            XCTAssertEqual(try store.load(), [second, first]) // A missing copy stays removable.
            try store.save([second])
            XCTAssertEqual(try store.load(), [second])
            XCTAssertEqual(try Data(contentsOf: store.audioURL(for: second)), bytes)
            XCTAssertEqual(try Data(contentsOf: source), bytes)
        }
    }

    func testBadUpdatesCannotReplaceValidIndexOrEscapeAudioFolder() throws {
        try withStore { store, folder in
            let source = folder.appending(component: "outside.wav")
            try Data([9]).write(to: source)
            let good = try store.stageAudio(from: source) { _ in 20 }
            try store.save([good])
            let invalid = Track(id: UUID(), title: "Outside", fileName: "../outside.wav", duration: 42)
            XCTAssertThrowsError(try store.save([invalid]))
            XCTAssertThrowsError(try store.removeAudio(for: invalid))
            XCTAssertEqual(try Data(contentsOf: source), Data([9]))
            XCTAssertThrowsError(try store.save([good, good]))
            XCTAssertEqual(try store.load(), [good])

            let index = folder.appending(component: "playlist.json")
            try JSONEncoder().encode([invalid]).write(to: index)
            XCTAssertThrowsError(try store.load())
            try Data("{".utf8).write(to: index)
            XCTAssertThrowsError(try store.load())
        }
    }

    func testRejectedImportsLeaveNoCopy() throws {
        try withStore { store, folder in
            let source = folder.appending(component: "sample.aac")
            try Data([0]).write(to: source)
            XCTAssertThrowsError(try store.stageAudio(from: source) { _ in .nan })
            XCTAssertThrowsError(try store.stageAudio(from: source) { _ in 0 })
            XCTAssertThrowsError(try store.stageAudio(from: source) { _ in throw CocoaError(.fileReadCorruptFile) })
            let names = try FileManager.default.contentsOfDirectory(
                at: folder.appending(component: "Audio"), includingPropertiesForKeys: nil
            )
            XCTAssertTrue(names.isEmpty)
            XCTAssertEqual(try store.load(), [])
        }
    }
}
