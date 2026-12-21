import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ReducerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FeverActivityAttributes.self) { context in
            LockScreenFeverView(
                childName: context.attributes.childName,
                timers: context.state.timers,
                isStale: context.isStale
            )
            .activityBackgroundTint(ReducerColors.canvas)
            .activitySystemActionForegroundColor(ReducerColors.ink)
            .widgetURL(FeverActivityAttributes.childURL(context.attributes.childID))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text("Fever in progress")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.attributes.childName)
                        .font(.caption)
                        .foregroundStyle(ReducerColors.muted)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.isStale {
                        Text("Intervals elapsed").font(.subheadline)
                    } else {
                        LiveTimerGroup(timers: context.state.timers)
                    }
                }
            } compactLeading: {
                Image(systemName: "thermometer.medium")
                    .foregroundStyle(ReducerColors.ink)
                    .accessibilityLabel("Fever in progress")
            } compactTrailing: {
                if let timer = featuredTimer(context.state) {
                    LiveCountdown(timer: timer)
                        .font(.caption2.weight(.semibold))
                        .frame(width: 45, alignment: .trailing)
                }
            } minimal: {
                Image(systemName: "timer")
                    .foregroundStyle(ReducerColors.ink)
                    .accessibilityLabel("Fever in progress")
            }
            .widgetURL(FeverActivityAttributes.childURL(context.attributes.childID))
        }
    }

    private func featuredTimer(_ state: FeverActivityAttributes.ContentState) -> FeverActivityAttributes.Timer? {
        state.timers.first { $0.medicineName == state.activeMedicineName }
            ?? state.timers.max { $0.end < $1.end }
    }
}

private struct LockScreenFeverView: View {
    let childName: String
    let timers: [FeverActivityAttributes.Timer]
    let isStale: Bool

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

            if isStale {
                Text("Intervals elapsed")
                    .font(.subheadline)
                    .foregroundStyle(ReducerColors.muted)
            } else {
                Rectangle()
                    .fill(ReducerColors.line)
                    .frame(height: 1)
                    .accessibilityHidden(true)
                LiveTimerGroup(timers: timers)
            }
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
