import CloudKit
import SwiftUI

struct CloudStatus: View {
    let store: FeverStore
    let child: Child

    var body: some View {
        if let log = store.data.cloudLogs[child.id] {
            let cloud = store.cloud
            let pending = child != log.base
            let conflict = cloud.conflicts[child.id] != nil
            let issue = cloud.issues[child.id]
            Button {
                Task { await cloud.refresh(store) }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Checked iCloud \(log.checked.formatted(date: .abbreviated, time: .shortened))",
                              systemImage: "icloud")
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
    let childID: UUID
    @State private var confirm = false
    @State private var remove = false
    @State private var sheet: ShareSheet?

    var body: some View {
        if let child = store.child(childID) {
            let cloud = store.cloud
            let log = store.data.cloudLogs[childID]
            let owner = log?.owner == CKCurrentUserDefaultName
            Section {
                if let log {
                    CloudStatus(store: store, child: child)
                    if let conflict = cloud.conflicts[childID] {
                        NavigationLink("Review conflicting edits") {
                            ConflictReview(store: store, conflict: conflict)
                        }
                    }
                    Button(owner ? "Invite or manage caregivers" : "Manage sharing",
                           systemImage: "person.2") {
                        Task { sheet = await cloud.sharing(childID, store: store) }
                    }
                    .disabled(cloud.busy || log.base != child || cloud.conflicts[childID] != nil)
                    Button(owner ? "Remove from iCloud" : "Leave shared log", role: .destructive) {
                        remove = true
                    }
                    .disabled(cloud.busy)
                    if cloud.pushWarning { Text("Background updates unavailable. Open Reducer to refresh.") }
                } else {
                    Button("Enable iCloud", systemImage: "icloud") { confirm = true }
                        .disabled(cloud.busy)
                }
            } header: {
                Text("iCloud sharing")
            } footer: {
                Text("Sync this child’s profile, fever history, temperatures and doses. Invited caregivers can view, edit and delete entries. Updates can be delayed. Each phone keeps its downloaded copy when sharing ends.")
            }
            .confirmationDialog("Upload \(child.name)’s full log to iCloud?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Enable iCloud") { Task { await cloud.enable(childID, store: store) } }
            } message: {
                Text("Includes name, birthday, weight and all past and future entries. You can invite a caregiver separately.")
            }
            .confirmationDialog(owner ? "Delete this log from iCloud for everyone?" : "Leave this shared log?",
                                isPresented: $remove, titleVisibility: .visible) {
                Button(owner ? "Remove from iCloud" : "Leave shared log", role: .destructive) {
                    Task { await cloud.disconnect(childID, store: store) }
                }
            } message: {
                Text("This phone keeps its local copy and stops syncing. Other phones may also retain downloaded copies.")
            }
            .sheet(item: $sheet, onDismiss: { Task { await cloud.refresh(store) } }) { item in
                CaregiverSheet(item: item, store: store)
            }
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
        func itemTitle(for csc: UICloudSharingController) -> String? { "Reducer fever log" }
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
