import ActivityKit
import Observation
import UserNotifications

@MainActor @Observable
final class SystemTimers {
    private(set) var alertStatus: UNAuthorizationStatus = .notDetermined
    private(set) var alertFailed = false
    private(set) var activityFailed = false
    private(set) var activitiesAllowed = true

    @ObservationIgnored private let center = UNUserNotificationCenter.current()
    @ObservationIgnored private var pending: ReducerData?
    @ObservationIgnored private var dismissals: [Task<Void, Never>] = []
    @ObservationIgnored private var syncing = false

    func requestAlerts() async -> Bool {
        await refreshPermissions()
        if alertStatus == .notDetermined {
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
                await refreshPermissions()
            } catch {
                alertFailed = true
            }
        }
        return alertsAllowed
    }

    var alertsAllowed: Bool {
        alertStatus == .authorized || alertStatus == .provisional || alertStatus == .ephemeral
    }

    func synchronize(_ data: ReducerData) {
        dismissals.forEach { $0.cancel() }
        dismissals.removeAll()
        pending = data
        guard !syncing else { return }
        syncing = true

        Task {
            while let data = pending {
                pending = nil
                await refreshPermissions()
                let plan = makePlan(data, now: .now)
                await reconcileAlerts(data.notifications ? plan : [])
                await reconcileActivities(data.liveActivities ? plan : [])
            }
            syncing = false
        }
    }

    private struct ChildTimers {
        var child: Child
        var timers: [FeverActivityAttributes.Timer]
        var activeMedicineName: String?
    }

    private func refreshPermissions() async {
        alertStatus = await center.notificationSettings().authorizationStatus
        activitiesAllowed = ActivityAuthorizationInfo().areActivitiesEnabled
    }

    private func makePlan(_ data: ReducerData, now: Date) -> [ChildTimers] {
        data.children.compactMap { child in
            guard child.activeFever != nil else { return nil }
            let doses = child.doses
            let timers = Medicine.allCases.compactMap { medicine -> FeverActivityAttributes.Timer? in
                guard let window = MedicationRules.window(
                    for: medicine, doses: doses, at: now, stagger: data.stagger
                ), window.end > now else { return nil }

                return .init(
                    medicineName: medicine.name, isMotrin: medicine == .ibuprofen,
                    start: window.start, end: window.end
                )
            }
            guard !timers.isEmpty else { return nil }
            let activeMedicineName = MedicationRules.activeDose(in: doses, at: now)?.medicine.name
            return ChildTimers(child: child, timers: timers, activeMedicineName: activeMedicineName)
        }
    }

    private func reconcileAlerts(_ plan: [ChildTimers]) async {
        let prefix = "reducer-medication-"
        var desired: [String: (UUID, FeverActivityAttributes.Timer)] = [:]
        if alertsAllowed {
            for item in plan {
                for timer in item.timers {
                    let time = timer.end.timeIntervalSince1970
                    let id = "\(prefix)\(item.child.id)-\(timer.medicineName)-\(time)"
                    desired[id] = (item.child.id, timer)
                }
            }
        }

        let existing = await center.pendingNotificationRequests()
            .map(\.identifier).filter { $0.hasPrefix(prefix) }
        let obsolete = existing.filter { desired[$0] == nil }
        center.removePendingNotificationRequests(withIdentifiers: obsolete)

        // Clear old reminders when a dose or session change invalidates their plan.
        let superseded = await center.deliveredNotifications()
            .map(\.request.identifier).filter { $0.hasPrefix(prefix) && desired[$0] == nil }
        center.removeDeliveredNotifications(withIdentifiers: superseded)

        alertFailed = false
        for (id, item) in desired where !existing.contains(id) {
            let seconds = item.1.end.timeIntervalSinceNow
            guard seconds > 0 else { continue }

            let content = UNMutableNotificationContent()
            content.title = "\(item.1.medicineName) timer ended"
            content.body = "Check your fever log before considering another dose."
            content.sound = .default
            content.userInfo = ["childID": item.0.uuidString]
            do {
                try await center.add(UNNotificationRequest(
                    identifier: id, content: content,
                    trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
                ))
            } catch {
                alertFailed = true
            }
        }
    }

    private func reconcileActivities(_ plan: [ChildTimers]) async {
        guard pending == nil else { return }
        let desired = activitiesAllowed ? plan : []
        var existing: [UUID: Activity<FeverActivityAttributes>] = [:]
        for activity in Activity<FeverActivityAttributes>.activities {
            let id = activity.attributes.childID
            if let item = desired.first(where: { $0.child.id == id }),
               item.child.name == activity.attributes.childName, existing[id] == nil {
                existing[id] = activity
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }

        activityFailed = false
        for item in desired {
            let state = FeverActivityAttributes.ContentState(
                timers: item.timers, activeMedicineName: item.activeMedicineName
            )
            let current = existing[item.child.id]
            guard let deadline = state.deadline, deadline > .now else {
                await current?.end(nil, dismissalPolicy: .immediate)
                continue
            }
            let content = ActivityContent(state: state, staleDate: deadline)
            let activity: Activity<FeverActivityAttributes>
            if let current {
                activity = current
                if current.content.state != state {
                    await current.update(content)
                }
            } else {
                do {
                    activity = try Activity.request(
                        attributes: FeverActivityAttributes(childID: item.child.id, childName: item.child.name),
                        content: content, pushType: nil
                    )
                } catch {
                    activityFailed = true
                    continue
                }
            }

            // A stale date refreshes the widget, but only end removes the activity.
            guard pending == nil else { return }
            dismissals.append(Task { [id = activity.id] in
                while deadline > .now {
                    try? await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
                    guard !Task.isCancelled else { return }
                }
                guard !Task.isCancelled else { return }
                for live in Activity<FeverActivityAttributes>.activities where live.id == id {
                    if live.content.state.deadline == deadline {
                        await live.end(nil, dismissalPolicy: .immediate)
                    }
                }
            })
        }
    }
}
