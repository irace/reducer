import CloudKit
import Observation
import UIKit

struct ShareSheet: Identifiable {
    let share: CKShare
    let container: CKContainer
    var id: CKRecord.ID { share.recordID }
}

@MainActor @Observable
final class CloudSync {
    static let containerID = "iCloud.me.irace.reducer"
    static let zoneName = "ReducerFamily"
    private(set) var familyIssue: String?
    @ObservationIgnored private lazy var container = CKContainer(identifier: Self.containerID)
    @ObservationIgnored private var tail: Task<Void, Never>?
    @ObservationIgnored private var subscriptions = Set<String>()
    private(set) var busy = false
    private(set) var issues: [UUID: String] = [:]
    private(set) var conflicts: [UUID: LogConflict] = [:]
    private(set) var pushWarning = false

    private enum Problem: LocalizedError {
        case account, collision, save, missing, invitation, linked, exists
        var errorDescription: String? {
            switch self {
            case .linked: "This phone is already syncing another log. Disconnect it before joining a different family."
            case .exists: "A family log already exists in iCloud. Choose Restore family log to reconnect."
            case .account: "Sign in to the original iCloud account to sync this log."
            case .collision: "A different copy of this child already exists on this phone. Nothing was replaced."
            case .save: "Couldn’t save the iCloud update on this phone."
            case .missing: "This log is unavailable in iCloud. Check sharing access. Your local copy is still here."
            case .invitation: "This invitation doesn’t grant editing access to a Reducer log."
            }
        }
    }

    private func serial(_ work: @escaping @MainActor () async -> Void) async {
        let previous = tail
        let task = Task { @MainActor in
            await previous?.value
            busy = true
            defer { busy = false }
            await work()
        }
        tail = task
        await task.value
    }

    private func account() async throws -> String {
        guard try await container.accountStatus() == .available else { throw Problem.account }
        return try await container.userRecordID().recordName
    }

    private func database(_ owner: String) -> CKDatabase {
        owner == CKCurrentUserDefaultName ? container.privateCloudDatabase : container.sharedCloudDatabase
    }

    private func zone(_ family: FamilyZone) -> CKRecordZone.ID {
        .init(zoneName: Self.zoneName, ownerName: family.owner)
    }

    private func shareID(_ family: FamilyZone) -> CKRecord.ID {
        .init(recordName: CKRecordNameZoneWideShare, zoneID: zone(family))
    }

    private func legacyRecord(_ id: UUID, owner: String) -> CKRecord.ID {
        .init(recordName: "log", zoneID: .init(zoneName: "Child-" + id.uuidString, ownerName: owner))
    }

    private func subscribe(_ db: CKDatabase, account: String) async {
        let key = "log-updates-\(db.databaseScope.rawValue)"
        guard !subscriptions.contains(account + key) else { return }
        UIApplication.shared.registerForRemoteNotifications()
        do {
            if (try? await db.subscription(for: key)) == nil {
                let subscription = CKDatabaseSubscription(subscriptionID: key)
                let info = CKSubscription.NotificationInfo()
                info.shouldSendContentAvailable = true
                subscription.notificationInfo = info
                _ = try await db.save(subscription)
            }
            subscriptions.insert(account + key)
        } catch { pushWarning = true }
    }

    private func read(_ record: CKRecord) throws -> Child {
        guard let asset = record["snapshot"] as? CKAsset, let url = asset.fileURL,
              record["version"] as? Int == 1 else { throw LogMerge.Failure.invalid }
        let child = try JSONDecoder().decode(Child.self, from: Data(contentsOf: url))
        try LogMerge.validate(child)
        let id = record.recordID
        guard record.recordType == "FeverLog",
              (id.zoneID.zoneName == Self.zoneName && id.recordName == child.id.uuidString)
                || id == legacyRecord(child.id, owner: id.zoneID.ownerName) else {
            throw LogMerge.Failure.invalid
        }
        return child
    }

    private func upload(_ child: Child, to record: CKRecord, in db: CKDatabase) async throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try JSONEncoder().encode(child).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        record["snapshot"] = CKAsset(fileURL: url)
        record["version"] = 1
        // A concurrent write must fail instead of replacing another caregiver’s dose.
        let result = try await db.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged)
        guard let saved = result.saveResults[record.recordID] else { throw Problem.save }
        _ = try saved.get()
    }

    func enable(_ store: FeverStore) async {
        await serial { [self] in
            do {
                guard !store.loadFailed, store.data.familyZone == nil, store.data.cloudLogs.isEmpty else { return }
                let family = FamilyZone(account: try await account(), owner: CKCurrentUserDefaultName)
                let db = database(family.owner)
                let zoneID = zone(family)
                // Never publish this phone’s history into an existing share on reinstall.
                guard try await !db.allRecordZones().contains(where: { $0.zoneID == zoneID }) else {
                    throw Problem.exists
                }
                _ = try await db.save(CKRecordZone(zoneID: zoneID))
                guard store.save({ $0.startFamily(family) }) else { throw Problem.save }
            } catch { store.errorMessage = error.localizedDescription }
        }
        await refresh(store)
    }

    // Enumerate the full small zone on every refresh so new children appear even
    // after a missed push. Fetch assets separately so one failed child can retry.
    private func children(in family: FamilyZone) async throws -> Set<UUID> {
        let db = database(family.owner)
        var ids = Set<UUID>()
        var token: CKServerChangeToken?
        while true {
            let page = try await db.recordZoneChanges(inZoneWith: zone(family), since: token, desiredKeys: [])
            for (_, change) in page.modificationResultsByID {
                let record = try change.get().record
                if record.recordType == "FeverLog", let id = UUID(uuidString: record.recordID.recordName) {
                    ids.insert(id)
                }
            }
            for deletion in page.deletions {
                if let id = UUID(uuidString: deletion.recordID.recordName) { ids.remove(id) }
            }
            if !page.moreComing { return ids }
            token = page.changeToken
        }
    }

    func refresh(_ store: FeverStore) async {
        guard !store.loadFailed, store.data.familyZone != nil || !store.data.cloudLogs.isEmpty else { return }
        await serial { [self] in
            do {
                let user = try await account()
                pushWarning = false
                var ids = Set(store.data.cloudLogs.keys)
                if let family = store.data.familyZone {
                    guard family.account == user else { throw Problem.account }
                    await subscribe(database(family.owner), account: user)
                    ids.formUnion(try await children(in: family))
                }
                familyIssue = nil
                for id in ids {
                    do {
                        if let log = store.data.cloudLogs[id], log.account != user { throw Problem.account }
                        for attempt in 0...2 {
                            do {
                                try await reconcile(id, store: store)
                                issues[id] = nil
                                break
                            } catch let error as CKError where error.code == .serverRecordChanged && attempt < 2 {
                                continue
                            }
                        }
                    } catch let error as CKError where [.unknownItem, .zoneNotFound, .userDeletedZone, .permissionFailure].contains(error.code) {
                        issues[id] = Problem.missing.localizedDescription
                    } catch { issues[id] = error.localizedDescription }
                }
            } catch {
                familyIssue = error.localizedDescription
            }
        }
    }

    func importChild(_ remote: Child, family: FamilyZone, store: FeverStore) throws {
        guard store.data.familyZone == family, store.data.cloudLogs[remote.id] == nil else { throw Problem.linked }
        let existing = store.child(remote.id)
        guard existing == nil || existing == remote else { throw Problem.collision }
        guard store.save({ data in
            if existing == nil { data.children.append(remote) }
            data.cloudLogs[remote.id] = family.link(remote, pending: false)
        }) else { throw Problem.save }
    }

    private func reconcile(_ id: UUID, store: FeverStore) async throws {
        let log = store.data.cloudLogs[id]
        let recordID: CKRecord.ID
        if let family = store.data.familyZone {
            recordID = CKRecord.ID(recordName: id.uuidString, zoneID: zone(family))
        } else if let log {
            recordID = legacyRecord(id, owner: log.owner)
        } else { throw Problem.missing }
        let db = database(recordID.zoneID.ownerName)
        let record: CKRecord
        do {
            record = try await db.record(for: recordID)
        } catch let error as CKError where error.code == .unknownItem && log?.pendingCreation == true {
            guard let child = store.child(id) else { throw Problem.missing }
            try await upload(child, to: CKRecord(recordType: "FeverLog", recordID: recordID), in: db)
            guard store.save({ data in
                data.cloudLogs[id]?.base = child
                data.cloudLogs[id]?.checked = .now
                data.cloudLogs[id]?.pendingCreation = false
            }) else { throw Problem.save }
            return
        }
        let remote = try read(record)
        if log == nil, let family = store.data.familyZone {
            try importChild(remote, family: family, store: store)
            return
        }
        try await integrate(remote, into: store) { child in
            try await upload(child, to: record, in: db)
        }
    }

    func integrate(_ remote: Child, into store: FeverStore, send: (Child) async throws -> Void) async throws {
        let id = remote.id
        guard let log = store.data.cloudLogs[id] else { throw Problem.missing }
        guard let local = store.child(id) else { throw Problem.missing }
        let mine = try LogMerge.merge(base: log.base, local: local, remote: remote, preferLocal: true)
        let theirs = try LogMerge.merge(base: log.base, local: local, remote: remote, preferLocal: false)
        guard mine == theirs else {
            if conflicts[id]?.local == local, conflicts[id]?.remote == remote { return }
            conflicts[id] = LogConflict(local: local, remote: remote, keepingLocal: mine, keepingRemote: theirs)
            return
        }
        conflicts[id] = nil
        // Save the merged log before awaiting the upload. Any further local edits
        // during that await remain different from the acknowledged version.
        try apply(mine, base: remote, store: store)
        if mine != remote {
            try await send(mine)
            guard store.save({ $0.cloudLogs[id]?.base = mine }) else { throw Problem.save }
        }
    }

    private func apply(_ child: Child, base: Child, store: FeverStore) throws {
        guard let index = store.data.children.firstIndex(where: { $0.id == child.id }),
              store.save({ data in
                  data.children[index] = child
                  data.cloudLogs[child.id]?.base = base
                  data.cloudLogs[child.id]?.checked = .now
                  data.cloudLogs[child.id]?.pendingCreation = false
              }) else { throw Problem.save }
    }

    func resolve(_ conflict: LogConflict, preferLocal: Bool, store: FeverStore) async {
        let id = conflict.local.id
        guard !busy, conflicts[id]?.id == conflict.id, store.child(id) == conflict.local else {
            store.errorMessage = "The log changed. Sync again before resolving."
            return
        }
        do {
            try apply(preferLocal ? conflict.keepingLocal : conflict.keepingRemote, base: conflict.remote, store: store)
            conflicts[id] = nil
            await refresh(store)
        } catch { store.errorMessage = error.localizedDescription }
    }

    func sharing(_ store: FeverStore) async -> ShareSheet? {
        var sheet: ShareSheet?
        await serial { [self] in
            do {
                guard let family = store.data.familyZone, try await account() == family.account else { throw Problem.account }
                let db = database(family.owner)
                let record: CKRecord
                do {
                    record = try await db.record(for: shareID(family))
                } catch let error as CKError where error.code == .unknownItem && family.owner == CKCurrentUserDefaultName {
                    let share = CKShare(recordZoneID: zone(family))
                    share.publicPermission = .none
                    share[CKShare.SystemFieldKey.title] = "Reducer family log"
                    record = try await db.save(share)
                }
                guard let share = record as? CKShare else { throw Problem.missing }
                sheet = ShareSheet(share: share, container: container)
            } catch { store.errorMessage = error.localizedDescription }
        }
        return sheet
    }

    private func detach(_ store: FeverStore, legacyID: UUID? = nil) {
        guard store.save({ data in
            if let legacyID { data.cloudLogs[legacyID] = nil }
            else { data.familyZone = nil; data.cloudLogs = [:] }
        }) else { return }
        if let legacyID {
            conflicts[legacyID] = nil
            issues[legacyID] = nil
        } else {
            conflicts = [:]
            issues = [:]
        }
        familyIssue = nil
    }

    func stoppedSharing(_ store: FeverStore) async {
        // The owner keeps syncing privately after ending a share in Apple's UI.
        guard let family = store.data.familyZone, family.owner != CKCurrentUserDefaultName else { return }
        await serial { [self] in
            if store.data.familyZone == family { detach(store) }
        }
    }

    func disconnect(_ store: FeverStore, legacyID: UUID? = nil) async {
        await serial { [self] in
            do {
                let user = try await account()
                let zoneID: CKRecordZone.ID
                if let family = store.data.familyZone, family.account == user, legacyID == nil {
                    zoneID = zone(family)
                } else if let legacyID, store.data.familyZone == nil,
                          let log = store.data.cloudLogs[legacyID], log.account == user {
                    zoneID = legacyRecord(legacyID, owner: log.owner).zoneID
                } else { throw Problem.account }
                let db = database(zoneID.ownerName)
                do {
                    if zoneID.ownerName == CKCurrentUserDefaultName {
                        try await db.deleteRecordZone(withID: zoneID)
                    } else if let legacyID {
                        let record = try await db.record(for: legacyRecord(legacyID, owner: zoneID.ownerName))
                        if let ref = record.share { try await db.deleteRecord(withID: ref.recordID) }
                    } else {
                        try await db.deleteRecord(withID: .init(recordName: CKRecordNameZoneWideShare, zoneID: zoneID))
                    }
                } catch let error as CKError where [.zoneNotFound, .userDeletedZone, .unknownItem].contains(error.code) {
                    // Already removed by another device.
                }
                detach(store, legacyID: legacyID)
            } catch { store.errorMessage = error.localizedDescription }
        }
    }

    func restore(_ store: FeverStore, invitation: CKShare.Metadata? = nil) async {
        guard !store.loadFailed else { return }
        await serial { [self] in
            do {
                let user = try await account()
                let family: FamilyZone
                if let invitation {
                    family = FamilyZone(account: user, owner: invitation.share.recordID.zoneID.ownerName)
                    guard invitation.containerIdentifier == Self.containerID,
                          invitation.participantPermission == .readWrite,
                          invitation.share.recordID == shareID(family) else { throw Problem.invitation }
                } else {
                    var zones: [CKRecordZone.ID] = []
                    for db in [container.privateCloudDatabase, container.sharedCloudDatabase] {
                        zones += try await db.allRecordZones().map(\.zoneID).filter { $0.zoneName == Self.zoneName }
                    }
                    guard let zoneID = zones.first else { throw Problem.missing }
                    guard zones.count == 1 else {
                        store.errorMessage = "Multiple family logs found. Open the invitation for the one you want."
                        return
                    }
                    family = FamilyZone(account: user, owner: zoneID.ownerName)
                }
                guard store.data.canJoin(family) else { throw Problem.linked }
                if let invitation, invitation.participantStatus != .accepted { _ = try await container.accept(invitation) }
                guard store.save({ $0.familyZone = family }) else { throw Problem.save }
            } catch { store.errorMessage = error.localizedDescription }
        }
        await refresh(store)
    }
}
