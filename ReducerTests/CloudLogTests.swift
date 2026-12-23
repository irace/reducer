import Foundation
import Testing
@testable import Reducer

struct CloudLogTests {
    private let dose = FeverEntry(time: .now, details: .dose(medicine: .ibuprofen, amount: nil))
    private var child: Child {
        Child(name: "Test", weight: Weight(value: 40, unit: .pounds), fevers: [Fever(entries: [dose])])
    }

    @Test func oldStoresRemainLocal() throws {
        let old = Data(#"{"children":[],"temperatureUnit":"°F","notifications":true,"liveActivities":false}"#.utf8)
        let data = try JSONDecoder().decode(ReducerData.self, from: old)
        #expect(data.cloudLogs.isEmpty)
        #expect(data.notifications)
    }

    @Test @MainActor func unsentEditsSurviveRestart() throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "log.json")
        let store = FeverStore(file: file)
        let base = child
        var local = base
        local.fevers[0].entries.removeAll()
        #expect(store.save {
            $0.children = [local]
            $0.cloudLogs[base.id] = CloudLog(account: "account", owner: "owner", base: base, checked: .now)
        })
        let reopened = FeverStore(file: file)
        #expect(reopened.child(base.id) == local)
        #expect(reopened.data.cloudLogs[base.id]?.base == base)
    }

    @Test func twoCaregiversAddEntriesAndRetry() throws {
        let base = child
        var a = base, b = base
        var extra = dose
        extra.id = UUID()
        a.fevers[0].entries.append(extra)
        b.fevers[0].entries.append(FeverEntry(time: .now, details: .temperature(celsius: 38, method: .unspecified)))
        let result = try LogMerge.merge(base: base, local: a, remote: b, preferLocal: true)
        #expect(result.fevers[0].entries.count == 3)
        #expect(try LogMerge.merge(base: base, local: a, remote: result, preferLocal: false) == result)
    }

    @Test func deletionAndIndependentChanges() throws {
        let base = child
        var a = base, b = base
        a.fevers[0].entries = []
        b.name = "Next"
        b.fevers[0].endedAt = .now
        let result = try LogMerge.merge(base: base, local: a, remote: b, preferLocal: true)
        #expect(result.name == b.name)
        #expect(result.fevers[0].endedAt != nil)
        #expect(result.fevers[0].entries.isEmpty)
        #expect(try LogMerge.merge(base: base, local: a, remote: b, preferLocal: false) == result)
    }

    @Test func conflictingEditsAndDeletionRequireChoice() throws {
        let base = child
        var a = base, b = base
        a.fevers[0].entries[0].time.addTimeInterval(-60)
        b.fevers[0].entries[0].time.addTimeInterval(60)
        for _ in 0..<2 {
            #expect(try LogMerge.merge(base: base, local: a, remote: b, preferLocal: true) == a)
            #expect(try LogMerge.merge(base: base, local: a, remote: b, preferLocal: false) == b)
            b.fevers.removeAll()
        }
    }

    @Test func competingSessionsAndDuplicateIDsAreRejected() throws {
        var base = child
        base.fevers = []
        var a = base, b = base
        a.fevers.append(Fever())
        b.fevers.append(Fever())
        #expect(throws: LogMerge.Failure.self) {
            try LogMerge.merge(base: base, local: a, remote: b, preferLocal: true)
        }
        a.fevers[0].entries = [dose, dose]
        #expect(throws: LogMerge.Failure.self) { try LogMerge.validate(a) }
    }

    @Test @MainActor func failedUploadRetriesWithoutLosingRemoteEntry() async throws {
        struct Offline: Error {}
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "log.json")
        let store = FeverStore(file: file)
        let base = child
        var local = base, remote = base
        local.fevers[0].entries = []
        let added = FeverEntry(time: .now, details: .temperature(celsius: 39, method: .unspecified))
        remote.fevers[0].entries.append(added)
        #expect(store.save {
            $0.children = [local]
            $0.cloudLogs[base.id] = CloudLog(account: "a", owner: "b", base: base, checked: .now)
        })
        do {
            try await store.cloud.integrate(remote, into: store) { _ in throw Offline() }
            Issue.record("Expected upload failure")
        } catch is Offline {}
        let reopened = FeverStore(file: file)
        #expect(reopened.data.cloudLogs[base.id]?.base == remote)
        #expect(reopened.child(base.id)?.fevers[0].entries == [added])
        var uploads: [Child] = []
        try await reopened.cloud.integrate(remote, into: reopened) { uploads.append($0) }
        let saved = try #require(uploads.first)
        #expect(saved.fevers[0].entries == [added])
        #expect(reopened.data.cloudLogs[base.id]?.base == saved)
        try await reopened.cloud.integrate(saved, into: reopened) { uploads.append($0) }
        #expect(uploads.count == 1)
    }

    @Test @MainActor func unresolvedDoseConflictDoesNotUploadOrReplaceLocalHistory() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FeverStore(file: directory.appending(path: "log.json"))
        let base = child
        var local = base, remote = base
        local.fevers[0].entries[0].time.addTimeInterval(60)
        remote.fevers[0].entries = []
        #expect(store.save {
            $0.children = [local]
            $0.cloudLogs[base.id] = CloudLog(account: "a", owner: "b", base: base, checked: .now)
        })
        try await store.cloud.integrate(remote, into: store) { _ in Issue.record("Unexpected upload") }
        #expect(store.cloud.conflicts[base.id]?.keepingRemote == remote)
        #expect(store.child(base.id) == local)
        #expect(store.data.cloudLogs[base.id]?.base == base)
        store.deleteEntry(dose, in: local.fevers[0].id, of: base.id)
        #expect(store.child(base.id) == local)
        #expect(store.errorMessage != nil)
    }
}

struct FamilyZoneTests {
    private let family = FamilyZone(account: "signed-in", owner: "owner")
    private var child: Child { Child(name: "Test", weight: Weight(value: 40, unit: .pounds)) }

    @Test func oneOptInCoversExistingAndFutureChildren() throws {
        let first = child, second = child, third = child
        var data = ReducerData(children: [first, second])
        data.startFamily(family)
        #expect(data.cloudLogs.count == 2)
        #expect(data.hasPendingChanges)
        let previous = data
        data.children.append(third)
        let added = data.trackNewChildren(since: previous)
        #expect(added)
        let restored = try JSONDecoder().decode(ReducerData.self, from: JSONEncoder().encode(data))
        #expect(restored.familyZone == family)
        #expect(restored.cloudLogs.count == 3)
        for profile in restored.children {
            let log = try #require(restored.cloudLogs[profile.id])
            #expect(log.pendingCreation == true)
            #expect(log.base == profile)
            #expect(log.owner == family.owner)
        }
    }

    @Test func aDeviceCannotMixFamiliesOrSilentlyExpandAnOldShare() {
        var data = ReducerData()
        #expect(data.canJoin(family))
        data.familyZone = family
        #expect(data.canJoin(family))
        #expect(!data.canJoin(FamilyZone(account: family.account, owner: "other")))
        #expect(!data.canJoin(FamilyZone(account: "other", owner: family.owner)))
        data.familyZone = nil
        let first = child
        data.cloudLogs[first.id] = CloudLog(account: family.account, owner: family.owner, base: first, checked: .now)
        #expect(!data.canJoin(family))
    }

    @Test @MainActor func joiningImportsOnlySharedProfilesAndLeavingKeepsCopies() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "log.json")
        let store = FeverStore(file: file)
        let local = child, shared = child, later = child
        #expect(store.save { $0.children = [local] })
        #expect(store.save { $0.familyZone = family })
        try store.cloud.importChild(shared, family: family, store: store)
        try store.cloud.importChild(later, family: family, store: store)
        #expect(store.data.cloudLogs[local.id] == nil)
        #expect(store.data.children == [local, shared, later])
        #expect(!store.data.hasPendingChanges)
        var collision = local
        collision.name = "Different"
        #expect(throws: (any Error).self) {
            try store.cloud.importChild(collision, family: family, store: store)
        }
        #expect(store.child(local.id) == local)
        #expect(store.data.cloudLogs[local.id] == nil)
        await store.cloud.stoppedSharing(store)
        let reopened = FeverStore(file: file)
        #expect(reopened.data.familyZone == nil)
        #expect(reopened.data.cloudLogs.isEmpty)
        #expect(reopened.data.children == [local, shared, later])
    }

    @Test func participantAddsChildOfflineWithoutSharingPrivateHistory() throws {
        let local = child, new = child
        var data = ReducerData(children: [local])
        data.familyZone = family
        let previous = data
        data.children.append(new)
        let added = data.trackNewChildren(since: previous)
        #expect(added)
        #expect(data.cloudLogs[local.id] == nil)
        #expect(data.cloudLogs[new.id]?.pendingCreation == true)
        #expect(data.cloudLogs[new.id]?.owner == family.owner)
    }
}
