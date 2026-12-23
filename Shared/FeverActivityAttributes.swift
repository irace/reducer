import ActivityKit
import Foundation

struct FeverActivityAttributes: ActivityAttributes {
    struct Timer: Codable, Hashable {
        var medicineName: String
        var isMotrin: Bool
        var start: Date
        var end: Date
    }

    struct ContentState: Codable, Hashable {
        var timers: [Timer]
        var activeMedicineName: String?

        var deadline: Date? { timers.map(\.end).max() }

        func runningTimers(at now: Date, isStale: Bool) -> [Timer] {
            isStale ? [] : timers.filter { $0.end > now }
        }
    }

    var childID: UUID
    var childName: String

    static func childURL(_ childID: UUID) -> URL {
        URL(string: "reducer://child/\(childID.uuidString)")!
    }
}
