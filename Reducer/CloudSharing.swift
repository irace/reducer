import CloudKit
import SwiftUI

struct CloudStatus: View {
    let store: FeverStore
    let child: Child

    var body: some View {
        if let log = store.data.cloudLogs[child.id] {
            let cloud = store.cloud
            let pending = log.pendingCreation == true || child != log.base
            let conflict = cloud.conflicts[child.id] != nil
            let issue = cloud.familyIssue ?? cloud.issues[child.id]
            Button {
                Task { await cloud.refresh(store) }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        if log.pendingCreation == true {
                            Label("Waiting for first sync", systemImage: "icloud.and.arrow.up")
                        } else {
                            Label("Checked iCloud \(log.checked.formatted(date: .abbreviated, time: .shortened))",
                                  systemImage: "icloud")
                        }
                        if let issue { Text(issue) }
                        if conflict { Text("Conflicting edits. Review this child in Settings.") }
                        if pending { Text("Changes on this phone haven’t synced.") }
                    }
                    Spacer()
                    if cloud.busy { ProgressView() } else { Image(systemName: "arrow.clockwise") }
                }
                .font(.footnote)
                .foregroundStyle(pending || conflict || issue != nil ? Theme.orange : Theme.muted)
                .multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            .disabled(cloud.busy)
            .accessibilityHint("Refresh iCloud")
        }
    }
}

struct CloudSettings: View {
    let store: FeverStore
    @State private var confirm = false
    @State private var remove = false
    @State private var legacy: Child?
    @State private var sheet: ShareSheet?

    private var cloud: CloudSync { store.cloud }
    private var owner: Bool { store.data.familyZone?.owner == CKCurrentUserDefaultName }
    private var legacyMode: Bool { store.data.familyZone == nil && !store.data.cloudLogs.isEmpty }

    var body: some View {
        Section {
            if legacyMode {
                ForEach(store.data.children) { child in
                    if store.data.cloudLogs[child.id] != nil {
                        Button("Disconnect \(child.name)", role: .destructive) { legacy = child }
                    }
                }
            } else if store.data.familyZone != nil {
                Button(owner ? "Invite or manage caregivers" : "Manage sharing", systemImage: "person.2") {
                    Task { sheet = await cloud.sharing(store) }
                }
                Button(owner ? "Remove family log from iCloud" : "Leave family log", role: .destructive) {
                    remove = true
                }
            } else {
                Button("Enable family log", systemImage: "icloud") { confirm = true }
                Button("Restore family log", systemImage: "icloud.and.arrow.down") {
                    Task { await cloud.restore(store) }
                }
            }
            if store.data.familyZone != nil || legacyMode {
                Button("Sync now", systemImage: "arrow.clockwise") { Task { await cloud.refresh(store) } }
                if store.data.hasPendingChanges { Text("Some changes haven’t synced yet.").foregroundStyle(Theme.orange) }
                if let error = cloud.familyIssue ?? cloud.issues.values.first {
                    Text(error).foregroundStyle(Theme.orange)
                }
                if cloud.pushWarning { Text("Background updates unavailable. Open Reducer to refresh.") }
                ForEach(store.data.children) { child in
                    if let conflict = cloud.conflicts[child.id] {
                        NavigationLink("Review edits for \(child.name)") {
                            ConflictReview(store: store, conflict: conflict)
                        }
                    }
                }
            }
        } header: {
            Text("Family log")
        } footer: {
            if legacyMode {
                Text("Disconnect individual iCloud logs before starting a family log. Local copies stay on this phone.")
            } else if store.data.familyZone != nil {
                Text("Everyone in the family log can add children, edit profiles and change or delete entries. New children sync automatically. Local-only profiles stay private. Updates can be delayed.")
            } else {
                Text("Enable iCloud to share all current and future children with one invitation. To join another caregiver’s family log, open their invitation. Existing local profiles stay private when joining.")
            }
        }
        .disabled(cloud.busy)
        .confirmationDialog("Upload all children to iCloud?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Enable family log") { Task { await cloud.enable(store) } }
        } message: {
            Text("Includes all names, birthdays, weights, temperatures and medication histories. Anyone you invite can view and edit all current and future children.")
        }
        .confirmationDialog(owner ? "Delete the family log from iCloud for everyone?" : "Leave this family log?",
                            isPresented: $remove, titleVisibility: .visible) {
            Button(owner ? "Remove from iCloud" : "Leave family log", role: .destructive) {
                Task { await cloud.disconnect(store) }
            }
        } message: {
            Text("All children stay on this phone and stop syncing. Other phones may retain downloaded copies.")
        }
        .confirmationDialog("Disconnect this individual log?", isPresented: Binding(
            get: { legacy != nil }, set: { if !$0 { legacy = nil } }
        ), titleVisibility: .visible, presenting: legacy) { child in
            Button("Disconnect", role: .destructive) { Task { await cloud.disconnect(store, legacyID: child.id) } }
        } message: { _ in
            Text("If you own this log, it will be deleted from iCloud for everyone. Otherwise you will leave it. Your local copy stays on this phone.")
        }
        .sheet(item: $sheet, onDismiss: { Task { await cloud.refresh(store) } }) { item in
            CaregiverSheet(item: item, store: store)
        }
    }
}

private struct CaregiverSheet: UIViewControllerRepresentable {
    let item: ShareSheet
    let store: FeverStore

    func makeCoordinator() -> Delegate { Delegate(store) }

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: item.share, container: item.container)
        controller.availablePermissions = [.allowPrivate, .allowReadWrite]
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {}

    @MainActor final class Delegate: NSObject, UICloudSharingControllerDelegate {
        let store: FeverStore
        init(_ store: FeverStore) { self.store = store }
        func itemTitle(for csc: UICloudSharingController) -> String? { "Reducer family log" }
        func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) {
            Task { await store.cloud.stoppedSharing(store) }
        }
        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
            store.errorMessage = error.localizedDescription
        }
    }
}

private struct ConflictReview: View {
    @Environment(\.dismiss) private var dismiss
    let store: FeverStore
    let conflict: LogConflict

    var body: some View {
        List {
            Text("Both phones changed the same information. Choose which version to keep for all conflicting edits. Both options include independent changes.")
            option(conflict.keepingLocal, local: true)
            option(conflict.keepingRemote, local: false)
        }
        .navigationTitle("Review edits")
    }

    private func option(_ child: Child, local: Bool) -> some View {
        Section(local ? "With this phone’s edits" : "With iCloud edits") {
            Text("\(child.name) · \(child.weight.value.formatted()) \(child.weight.unit.rawValue)")
            if let birthday = child.birthday { Text(birthday.date, style: .date) }
            ForEach(child.fevers) { fever in
                Text("\(fever.startedAt.formatted()) – \(fever.endedAt?.formatted() ?? "Active")").bold()
                ForEach(fever.entries) { entry in
                    VStack(alignment: .leading) {
                        Text(entry.time.formatted())
                        switch entry.details {
                        case let .temperature(celsius, method):
                            Text("\(celsius.formatted()) °C · \(method.rawValue)")
                        case let .dose(medicine, amount):
                            Text(medicine.name)
                            if let amount {
                                Text("\(amount.value.formatted()) \(amount.unit.rawValue)")
                                if let strength = amount.labelStrengthMGPerFiveML { Text("\(strength) mg / 5 mL") }
                            }
                        }
                    }
                }
            }
            Button(local ? "Keep this phone’s edits" : "Keep iCloud edits") {
                Task {
                    await store.cloud.resolve(conflict, preferLocal: local, store: store)
                    dismiss()
                }
            }
            .disabled(store.cloud.busy)
        }
    }
}
