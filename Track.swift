import Foundation

/// Only a relative name is persisted, since the app container can move.
struct Track: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let title: String
    let fileName: String
    let duration: TimeInterval
}
