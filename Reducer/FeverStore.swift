import Foundation
import Observation

@MainActor @Observable
final class FeverStore {
    let cloud = CloudSync()
    private(set) var data = ReducerData()
    private(set) var loadFailed = false
    var errorMessage: String?

    private let file: URL

    init(file: URL = URL.applicationSupportDirectory
        .appending(path: "Reducer", directoryHint: .isDirectory)
        .appending(path: "FeverLog-v1.json", directoryHint: .notDirectory)
    ) {
        self.file = file
        reload()
    }

    func reload() {
        do {
            data = try JSONDecoder().decode(ReducerData.self, from: Data(contentsOf: file))
            loadFailed = false
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            data = ReducerData()
            loadFailed = false
        } catch {
            loadFailed = true
        }
    }

    @discardableResult
    func save(_ update: (inout ReducerData) -> Void) -> Bool {
        guard !loadFailed else { return false }
        var updated = data
        update(&updated)
        let added = updated.trackNewChildren(since: data)
        guard updated != data else { return true }

        do {
            var directory = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var attributes = URLResourceValues()
            attributes.isExcludedFromBackup = true
            try directory.setResourceValues(attributes)
            try JSONEncoder().encode(updated).write(
                to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
            )
            let needsUpload = updated.cloudLogs == data.cloudLogs && updated.children.contains { child in
                updated.cloudLogs[child.id] != nil && self.child(child.id) != child
            }
            data = updated
            if added || needsUpload { Task { await cloud.refresh(self) } }
            return true
        } catch {
            errorMessage = "Your change could not be saved. Try again before closing this screen."
            return false
        }
    }

    func child(_ id: Child.ID) -> Child? {
        data.children.first { $0.id == id }
    }

    @discardableResult
    func updateChild(_ id: Child.ID, _ update: (inout Child) -> Void) -> Bool {
        guard let index = data.children.firstIndex(where: { $0.id == id }) else { return false }
        return save { update(&$0.children[index]) }
    }

    @discardableResult
    func updateFever(_ feverID: Fever.ID, of childID: Child.ID, _ update: (inout Fever) -> Void) -> Bool {
        guard let index = child(childID)?.fevers.firstIndex(where: { $0.id == feverID }) else { return false }
        return updateChild(childID) { update(&$0.fevers[index]) }
    }

    @discardableResult
    func endFever(_ feverID: Fever.ID, of childID: Child.ID) -> Bool {
        guard child(childID)?.activeFever?.id == feverID else { return false }
        return updateFever(feverID, of: childID) { fever in
            let end = fever.entries.map(\.time).max() ?? fever.startedAt
            // Every entry may have been backdated to before the session was created.
            fever.startedAt = min(fever.startedAt, end)
            fever.endedAt = end
        }
    }

    func resumeFever(_ feverID: Fever.ID, of childID: Child.ID) -> Bool {
        guard let child = child(childID), child.activeFever == nil else {
            errorMessage = "End the current fever before resuming another one."
            return false
        }
        return updateFever(feverID, of: childID) { $0.endedAt = nil }
    }

    func deleteFever(_ feverID: Fever.ID, of childID: Child.ID) -> Bool {
        updateChild(childID) { $0.fevers.removeAll { $0.id == feverID } }
    }

    func restoreFever(_ fever: Fever, of childID: Child.ID) -> Bool {
        guard let child = child(childID) else { return false }
        if let existing = child.fevers.first(where: { $0.id == fever.id }) { return existing == fever }
        guard fever.endedAt != nil || child.activeFever == nil else {
            errorMessage = "End the current fever before restoring another active session."
            return false
        }
        return updateChild(childID) { $0.fevers.append(fever) }
    }

    func updateFeverTimes(_ feverID: Fever.ID, of childID: Child.ID, startedAt: Date, endedAt: Date?) -> Bool {
        guard let fever = child(childID)?.fevers.first(where: { $0.id == feverID }),
              (fever.endedAt == nil) == (endedAt == nil) else {
            errorMessage = "This fever changed while you were editing. Close this screen and try again."
            return false
        }
        let now = Date.now
        guard startedAt <= now, endedAt.map({ (startedAt...now).contains($0) }) ?? true else {
            errorMessage = "Check that the start and end times are in order and are not in the future."
            return false
        }
        return updateFever(feverID, of: childID) { fever in
            fever.startedAt = startedAt
            fever.endedAt = endedAt
        }
    }

    func deleteEntry(_ entry: FeverEntry, in feverID: UUID, of childID: UUID) {
        guard let fever = child(childID)?.fevers.first(where: { $0.id == feverID }),
              fever.entries.contains(entry) else {
            errorMessage = "This entry changed. Review the log before deleting."
            return
        }
        updateFever(feverID, of: childID) { $0.entries.removeAll { $0.id == entry.id } }
    }

    func saveEntry(
        _ entry: FeverEntry, in feverID: Fever.ID, of childID: Child.ID, temperatureUnit: TemperatureUnit? = nil
    ) -> Bool {
        guard let childIndex = data.children.firstIndex(where: { $0.id == childID }),
              let feverIndex = data.children[childIndex].fevers.firstIndex(where: { $0.id == feverID })
        else { return false }

        return save { updated in
            if let temperatureUnit { updated.temperatureUnit = temperatureUnit }
            var entries = updated.children[childIndex].fevers[feverIndex].entries
            if let index = entries.firstIndex(where: { $0.id == entry.id }) {
                entries[index] = entry
            } else {
                entries.append(entry)
            }
            updated.children[childIndex].fevers[feverIndex].entries = entries
        }
    }
}
