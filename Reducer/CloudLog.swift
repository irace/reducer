import Foundation

/// One device joins one family zone. CloudKit owns the participant list.
struct FamilyZone: Codable, Equatable {
    let account: String
    let owner: String

    func link(_ child: Child, pending: Bool) -> CloudLog {
        CloudLog(account: account, owner: owner, base: child, checked: .now, pendingCreation: pending)
    }
}

/// Persist the last common version atomically with the editable child. A difference
/// between them is an unsent edit, even after a crash or an offline restart.
struct CloudLog: Codable, Equatable {
    let account: String
    let owner: String
    var base: Child
    var checked: Date
    // The initial snapshot is durable so an ambiguous upload can be retried.
    var pendingCreation: Bool?
}

struct LogConflict: Identifiable {
    let id = UUID()
    let local: Child
    let remote: Child
    let keepingLocal: Child
    let keepingRemote: Child
}

enum LogMerge {
    enum Failure: LocalizedError {
        case invalid, concurrentSessions
        var errorDescription: String? {
            switch self {
            case .invalid: "This iCloud log is incompatible. No changes were applied."
            case .concurrentSessions: "Two fever sessions are active. Check with the other caregiver and end one session, then sync again."
            }
        }
    }

    static func validate(_ child: Child) throws {
        let ids = child.fevers.flatMap { $0.entries.map(\.id) }
        guard Set(ids).count == ids.count, Set(child.fevers.map(\.id)).count == child.fevers.count else {
            throw Failure.invalid
        }
        guard child.fevers.filter({ $0.endedAt == nil }).count <= 1 else { throw Failure.concurrentSessions }
    }

    // Run with both preferences. A difference requires an explicit decision.
    // Absence relative to the common version represents a deletion.
    static func merge(base: Child, local: Child, remote: Child, preferLocal: Bool) throws -> Child {
        guard local.id == remote.id, base.id == local.id else { throw Failure.invalid }
        try validate(local)
        try validate(remote)
        func pick<T: Equatable>(_ old: T, _ mine: T, _ theirs: T) -> T {
            if mine == old { return theirs }
            if theirs == old { return mine }
            return preferLocal ? mine : theirs
        }

        func combine<T: Equatable & Identifiable>(_ old: [T], _ mine: [T], _ theirs: [T],
            mergeBoth: (T, T, T) -> T) -> [T] {
            let a = Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0) })
            let b = Dictionary(uniqueKeysWithValues: mine.map { ($0.id, $0) })
            let c = Dictionary(uniqueKeysWithValues: theirs.map { ($0.id, $0) })
            // Keep server order so clients converge without rewriting array permutations.
            return (theirs + mine.filter { c[$0.id] == nil }).compactMap { item in
                let id = item.id
                if let original = a[id], let left = b[id], let right = c[id] {
                    return mergeBoth(original, left, right)
                }
                return pick(a[id], b[id], c[id])
            }
        }

        var result = pick(profile(base), profile(local), profile(remote))
        result.fevers = combine(base.fevers, local.fevers, remote.fevers) { old, mine, theirs in
            var fever = pick(session(old), session(mine), session(theirs))
            fever.entries = combine(old.entries, mine.entries, theirs.entries, mergeBoth: pick)
            return fever
        }
        try validate(result)
        return result
    }

    private static func profile(_ child: Child) -> Child {
        var profile = child
        profile.fevers = []
        return profile
    }

    private static func session(_ fever: Fever) -> Fever {
        var session = fever
        session.entries = []
        return session
    }
}
