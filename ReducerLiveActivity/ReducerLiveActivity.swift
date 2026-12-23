import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ReducerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FeverActivityAttributes.self) { context in
            let timers = context.state.runningTimers(at: .now, isStale: context.isStale)
            Group {
                if !timers.isEmpty {
                    LockScreenFeverView(childName: context.attributes.childName, timers: timers)
                }
            }
            .activityBackgroundTint(timers.isEmpty ? .clear : ReducerColors.canvas)
            .activitySystemActionForegroundColor(ReducerColors.ink)
            .widgetURL(FeverActivityAttributes.childURL(context.attributes.childID))
        } dynamicIsland: { context in
            let timers = context.state.runningTimers(at: .now, isStale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if !timers.isEmpty {
                        Text("Fever in progress")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if !timers.isEmpty {
                        Text(context.attributes.childName)
                            .font(.caption)
                            .foregroundStyle(ReducerColors.muted)
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if !timers.isEmpty {
                        LiveTimerGroup(timers: timers)
                    }
                }
            } compactLeading: {
                if !timers.isEmpty {
                    Image(systemName: "thermometer.medium")
                        .foregroundStyle(ReducerColors.ink)
                        .accessibilityLabel("Fever in progress")
                }
            } compactTrailing: {
                if let timer = timers.first(where: { $0.medicineName == context.state.activeMedicineName })
                    ?? timers.max(by: { $0.end < $1.end }) {
                    LiveCountdown(timer: timer)
                        .font(.caption2.weight(.semibold))
                        .frame(width: 45, alignment: .trailing)
                }
            } minimal: {
                if !timers.isEmpty {
                    Image(systemName: "timer")
                        .foregroundStyle(ReducerColors.ink)
                        .accessibilityLabel("Fever in progress")
                }
            }
            .widgetURL(FeverActivityAttributes.childURL(context.attributes.childID))
        }
    }
}

private struct LockScreenFeverView: View {
    let childName: String
    let timers: [FeverActivityAttributes.Timer]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("Fever in progress")
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)
                    .layoutPriority(1)
                Text("·")
                    .accessibilityHidden(true)
                Text(childName)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)

            Rectangle()
                .fill(ReducerColors.line)
                .frame(height: 1)
                .accessibilityHidden(true)
            LiveTimerGroup(timers: timers)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .foregroundStyle(ReducerColors.ink)
    }
}

private struct LiveTimerGroup: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let timers: [FeverActivityAttributes.Timer]

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 14))

        layout {
            ForEach(timers.sorted { $0.end < $1.end }, id: \.medicineName) { timer in
                VStack(alignment: .leading, spacing: 3) {
                    Text(timer.medicineName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ReducerColors.muted)
                    LiveCountdown(timer: timer)
                        .font(.system(.title3, design: .monospaced, weight: .semibold))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct LiveCountdown: View {
    let timer: FeverActivityAttributes.Timer

    var body: some View {
        Text(timerInterval: timer.start...timer.end, countsDown: true, showsHours: true)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.70)
            .foregroundStyle(ReducerColors.medicine(isMotrin: timer.isMotrin))
    }
}
