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
    private static let prefix = "Child-"
    @ObservationIgnored private lazy var container = CKContainer(identifier: Self.containerID)
    @ObservationIgnored private var tail: Task<Void, Never>?
    @ObservationIgnored private var subscriptions = Set<String>()
    private(set) var busy = false
    private(set) var issues: [UUID: String] = [:]
    private(set) var conflicts: [UUID: LogConflict] = [:]
    private(set) var pushWarning = false

    private enum Problem: LocalizedError {
        case account, collision, save, missing, invitation
        var errorDescription: String? {
            switch self {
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

    private func zone(_ id: UUID, owner: String = CKCurrentUserDefaultName) -> CKRecordZone.ID {
        .init(zoneName: Self.prefix + id.uuidString, ownerName: owner)
    }

    private func root(_ zone: CKRecordZone.ID) -> CKRecord.ID {
        .init(recordName: "log", zoneID: zone)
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
        guard record.recordID.zoneID.zoneName == Self.prefix + child.id.uuidString else {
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

    private func attach(_ child: Child, owner: String, account: String, store: FeverStore,
                        importing: Bool) throws {
        if importing, store.child(child.id) != nil { throw Problem.collision }
        guard store.save({ data in
            if importing { data.children.append(child) }
            data.cloudLogs[child.id] = CloudLog(account: account, owner: owner, base: child, checked: .now)
        }) else { throw Problem.save }
        issues[child.id] = nil
    }

    func enable(_ id: UUID, store: FeverStore) async {
        await serial { [self] in
            do {
                guard !store.loadFailed, store.data.cloudLogs[id] == nil, let child = store.child(id) else { return }
                let user = try await account()
                let db = container.privateCloudDatabase
                let zoneID = zone(id)
                _ = try await db.save(CKRecordZone(zoneID: zoneID))
                let record = CKRecord(recordType: "FeverLog", recordID: root(zoneID))
                do {
                    try await upload(child, to: record, in: db)
                } catch let error as CKError where error.code == .serverRecordChanged {
                    // A previous enable may have uploaded successfully before the local write failed.
                    let existing = try read(await db.record(for: record.recordID))
                    guard existing == child else { throw Problem.collision }
                }
                try attach(child, owner: zoneID.ownerName, account: user, store: store, importing: false)
                await subscribe(db, account: user)
                if store.child(id) != child { try await reconcile(id, store: store) }
            } catch { store.errorMessage = error.localizedDescription }
        }
    }

    func refresh(_ store: FeverStore) async {
        guard !store.loadFailed, !store.data.cloudLogs.isEmpty else { return }
        await serial { [self] in
            do {
                let user = try await account()
                pushWarning = false
                for (id, log) in store.data.cloudLogs {
                    guard log.account == user else { issues[id] = Problem.account.localizedDescription; continue }
                    await subscribe(database(log.owner), account: user)
                    do {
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
                for id in store.data.cloudLogs.keys { issues[id] = error.localizedDescription }
            }
        }
    }

    private func reconcile(_ id: UUID, store: FeverStore) async throws {
        guard let log = store.data.cloudLogs[id] else { return }
        let db = database(log.owner)
        let record = try await db.record(for: root(zone(id, owner: log.owner)))
        try await integrate(read(record), into: store) { child in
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

    func sharing(_ id: UUID, store: FeverStore) async -> ShareSheet? {
        var sheet: ShareSheet?
        await serial { [self] in
            do {
                guard let log = store.data.cloudLogs[id], try await account() == log.account else { throw Problem.account }
                let db = database(log.owner)
                let record = try await db.record(for: root(zone(id, owner: log.owner)))
                let share: CKShare
                if let ref = record.share {
                    guard let existing = try await db.record(for: ref.recordID) as? CKShare else { throw Problem.missing }
                    share = existing
                } else {
                    guard log.owner == CKCurrentUserDefaultName else { throw Problem.missing }
                    let new = CKShare(rootRecord: record)
                    new.publicPermission = .none
                    new[CKShare.SystemFieldKey.title] = "Reducer fever log"
                    let saved = try await db.modifyRecords(saving: [record, new], deleting: [], atomically: true)
                    guard let result = saved.saveResults[new.recordID], let created = try result.get() as? CKShare else {
                        throw Problem.save
                    }
                    share = created
                }
                sheet = ShareSheet(share: share, container: container)
            } catch { store.errorMessage = error.localizedDescription }
        }
        return sheet
    }

    func disconnect(_ id: UUID, store: FeverStore) async {
        await serial { [self] in
            do {
                guard let log = store.data.cloudLogs[id], try await account() == log.account else { throw Problem.account }
                let db = database(log.owner)
                let zoneID = zone(id, owner: log.owner)
                do {
                    if log.owner == CKCurrentUserDefaultName {
                        try await db.deleteRecordZone(withID: zoneID)
                    } else {
                        let record = try await db.record(for: root(zoneID))
                        if let ref = record.share { try await db.deleteRecord(withID: ref.recordID) }
                    }
                } catch let error as CKError where [.zoneNotFound, .userDeletedZone, .unknownItem].contains(error.code) {
                    // Already removed by another device.
                }
                if store.save({ $0.cloudLogs[id] = nil }) {
                    conflicts[id] = nil
                    issues[id] = nil
                }
            } catch { store.errorMessage = error.localizedDescription }
        }
    }

    func restore(_ store: FeverStore, invitation: CKShare.Metadata? = nil) async {
        guard !store.loadFailed else { return }
        await serial { [self] in
            do {
                let user = try await account()
                var zones: [CKRecordZone.ID] = []
                if let invitation {
                    guard invitation.containerIdentifier == Self.containerID,
                          invitation.participantPermission == .readWrite,
                          let rootID = invitation.hierarchicalRootRecordID, rootID == root(rootID.zoneID),
                          rootID.zoneID.zoneName.hasPrefix(Self.prefix) else { throw Problem.invitation }
                    if invitation.participantStatus != .accepted { _ = try await container.accept(invitation) }
                    zones = [rootID.zoneID]
                } else {
                    for db in [container.privateCloudDatabase, container.sharedCloudDatabase] {
                        zones += try await db.allRecordZones().map(\.zoneID).filter { $0.zoneName.hasPrefix(Self.prefix) }
                    }
                }
                if zones.isEmpty { store.errorMessage = "No Reducer logs found in iCloud." }
                for zoneID in zones {
                    do {
                        let db = database(zoneID.ownerName)
                        let child = try read(await db.record(for: root(zoneID)))
                        if let log = store.data.cloudLogs[child.id], log.owner == zoneID.ownerName, log.account == user { continue }
                        try attach(child, owner: zoneID.ownerName, account: user, store: store, importing: true)
                    } catch { store.errorMessage = error.localizedDescription }
                }
            } catch { store.errorMessage = error.localizedDescription }
        }
        await refresh(store)
    }
}
