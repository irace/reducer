import SwiftUI

struct TemperatureCard: View {
    let entries: [FeverEntry]
    let unit: TemperatureUnit
    let birthday: Birthday?

    private struct Reading {
        var time: Date
        var celsius: Double
        var method: TemperatureMethod
    }

    private var readings: [Reading] {
        entries.compactMap { entry in
            guard case let .temperature(celsius, method) = entry.details else { return nil }
            return Reading(time: entry.time, celsius: celsius, method: method)
        }
        .sorted { $0.time < $1.time }
    }

    var body: some View {
        let readings = readings
        let latest = readings.last
        let band = latest.flatMap {
            EarTemperatureBand.classify(celsius: $0.celsius, method: $0.method, birthday: birthday, at: $0.time)
        }
        let accent = band?.color ?? Theme.ink

        HStack(spacing: 13) {
            ThermometerGauge(celsius: latest?.celsius, color: band?.color ?? Theme.muted)
                .frame(width: 47, height: 84)
            ViewThatFits(in: .horizontal) {
                if readings.count > 1 {
                    HStack(spacing: 10) {
                        reading(latest, band: band).fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 0)
                        sparkline(Array(readings.suffix(8)), color: accent).frame(width: 82, height: 46)
                    }
                }
                reading(latest, band: band)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .tile()
        .accessibilityElement(children: .combine)
    }

    private func reading(_ latest: Reading?, band: EarTemperatureBand?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let latest {
                Text(unit.formattedReading(celsius: latest.celsius))
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .tracking(-1.4)
                    .monospacedDigit()
                    .foregroundStyle(band?.color ?? Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                if let band {
                    Text(band.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(band.color)
                }
                Text(latest.time, format: .dateTime.month(.abbreviated).day().hour().minute())
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            } else {
                Text("No temperatures logged")
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .foregroundStyle(Theme.ink)
            }
        }
    }

    private func sparkline(_ points: [Reading], color: Color) -> some View {
        Canvas { context, size in
            let padding: CGFloat = 5
            let minValue = points.map(\.celsius).min() ?? 0
            let maxValue = points.map(\.celsius).max() ?? 0
            let duration = points.last?.time.timeIntervalSince(points[0].time) ?? 0
            let range = max(0.7, maxValue - minValue)
            let center = (minValue + maxValue) / 2
            let positions = points.enumerated().map { index, value in
                let fraction = duration > 0
                    ? value.time.timeIntervalSince(points[0].time) / duration
                    : Double(index) / Double(points.count - 1)
                return CGPoint(
                    x: padding + fraction * (size.width - padding * 2),
                    y: size.height / 2 - (value.celsius - center) / range * (size.height - padding * 2)
                )
            }
            guard let last = positions.last else { return }
            for fraction in [0.25, 0.5, 0.75] {
                let y = size.height * fraction
                var grid = Path()
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(grid, with: .color(Theme.line), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }
            let line = Path { path in
                path.addLines(positions)
            }
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            context.fill(Path(ellipseIn: CGRect(x: last.x - 3.5, y: last.y - 3.5, width: 7, height: 7)), with: .color(color))
        }
        .accessibilityHidden(true)
    }
}

private struct ThermometerGauge: View {
    let celsius: Double?
    let color: Color

    var body: some View {
        Canvas { context, size in
            let tube = CGRect(x: 14, y: 9, width: 9, height: 53)
            let bulb = CGRect(x: 9.5, y: 53, width: 18, height: 18)
            let glass = Path { path in
                path.move(to: CGPoint(x: tube.minX, y: bulb.midY - 8))
                path.addLine(to: CGPoint(x: tube.minX, y: tube.minY + 4.5))
                path.addArc(center: CGPoint(x: tube.midX, y: tube.minY + 4.5),
                            radius: 4.5, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                path.addLine(to: CGPoint(x: tube.maxX, y: bulb.midY - 8))
                path.addQuadCurve(to: CGPoint(x: bulb.maxX + 1, y: bulb.midY),
                                  control: CGPoint(x: bulb.maxX + 1, y: bulb.midY - 5))
                path.addCurve(to: CGPoint(x: bulb.minX - 1, y: bulb.midY),
                              control1: CGPoint(x: bulb.maxX + 1, y: bulb.maxY + 4),
                              control2: CGPoint(x: bulb.minX - 1, y: bulb.maxY + 4))
                path.addQuadCurve(to: CGPoint(x: tube.minX, y: bulb.midY - 8),
                                  control: CGPoint(x: bulb.minX - 1, y: bulb.midY - 5))
                path.closeSubpath()
            }
            context.fill(glass, with: .color(Theme.raised))
            context.stroke(glass, with: .color(Theme.muted.opacity(0.66)), lineWidth: 1.15)

            if let celsius {
                let level = min(1, max(0.10, (celsius - 34) / 8))
                let height = 5 + 42 * level
                let column = CGRect(x: tube.midX - 2, y: bulb.midY - height, width: 4, height: height)
                context.fill(Path(roundedRect: column, cornerRadius: 2), with: .color(color))
                context.fill(Path(ellipseIn: bulb.insetBy(dx: 3, dy: 3)), with: .color(color))
            }

            for tick in 0..<6 {
                let y = 15.0 + Double(tick) * 7
                var line = Path()
                let endX = size.width - (tick.isMultiple(of: 2) ? 7 : 11)
                line.move(to: CGPoint(x: 28, y: y))
                line.addLine(to: CGPoint(x: endX, y: y))
                context.stroke(line, with: .color(Theme.muted.opacity(0.58)),
                               style: StrokeStyle(lineWidth: 1, lineCap: .round))
            }
        }
        .background(Theme.canvas, in: .rect(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Theme.line))
        .accessibilityHidden(true)
    }
}

struct MedicineTimersCard: View {
    let doses: [TimedDose]
    let stagger: Bool
    let logMedicine: (Medicine) -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let now = timeline.date
            let clocks = MedicationRules.clocks(doses: doses, at: now, stagger: stagger)
            let next = clocks.first?.pendingWindow(at: now)?.end
            let active = MedicationRules.activeDose(in: doses, at: now)?.medicine

            VStack(spacing: 0) {
                ForEach(clocks) { clock in
                    if clock.id != clocks.first?.id {
                        Divider().overlay(Theme.line).padding(.leading, 71)
                    }
                    timerRow(clock, now: now, next: next, active: active)
                }
            }
            .padding(.vertical, 3)
            .foregroundStyle(Theme.ink)
            .tile()
        }
    }

    @ViewBuilder
    private func timerRow(_ clock: MedicationClock, now: Date, next: Date?, active: Medicine?) -> some View {
        let window = clock.pendingWindow(at: now)
        if let window {
            timerRowContent(clock, now: now, next: next, active: active, window: window)
                .accessibilityElement(children: .combine)
        } else {
            Button {
                logMedicine(clock.medicine)
            } label: {
                timerRowContent(clock, now: now, next: next, active: active, window: nil)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Open the \(clock.medicine.name) dose log")
        }
    }

    private func timerRowContent(
        _ clock: MedicationClock, now: Date, next: Date?, active: Medicine?, window: MedicationWindow?
    ) -> some View {
        let isNext = window != nil && window?.end == next

        return HStack(alignment: .center, spacing: 12) {
            DosingCup(isActive: active == clock.medicine, color: clock.medicine.timerColor)
                .frame(width: 43, height: 49)
            VStack(alignment: .leading, spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        medicineName(clock)
                        Spacer(minLength: 0)
                        timerValue(clock, now: now, window: window)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        medicineName(clock)
                        timerValue(clock, now: now, window: window)
                    }
                }

                if let window {
                    Text(isNext ? "Next interval · \(window.limit.title)" : window.limit.title)
                        .font(.caption.weight(isNext ? .semibold : .regular))
                        .foregroundStyle(isNext ? Theme.ink : Theme.muted)
                }
                if let last = clock.lastDose {
                    Text(elapsedDoseText(since: last, at: now))
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                if let window {
                    ProgressView(value: window.remainingFraction(at: now))
                        .progressViewStyle(.linear)
                        .tint(clock.medicine.timerColor)
                        .padding(.top, 3)
                        .accessibilityHidden(true)
                }
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
    }

    private func medicineName(_ clock: MedicationClock) -> some View {
        Text(clock.medicine.name)
            .font(.headline)
            .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private func timerValue(_ clock: MedicationClock, now: Date, window: MedicationWindow?) -> some View {
        if let window {
            let remaining = Duration.seconds(ceil(window.end.timeIntervalSince(now)))
            Text(remaining.formatted(.time(pattern: .hourMinuteSecond)))
                .font(.system(.title2, design: .monospaced, weight: .semibold))
                .foregroundStyle(clock.medicine.timerColor)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel(remaining.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide)))
        } else if clock.window != nil {
            Label("Interval clear", systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.green)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Theme.green.opacity(0.12), in: .capsule)
        } else {
            Label("Log dose", systemImage: "plus.circle")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.muted)
        }
    }

    private func elapsedDoseText(since dose: Date, at now: Date) -> String {
        let seconds = floor(now.timeIntervalSince(dose) / 60) * 60
        guard seconds >= 60 else { return "Last given just now" }
        let duration = Duration.seconds(seconds).formatted(
            .units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2)
        )
        return "Last given \(duration) ago"
    }
}

private struct DosingCup: View {
    let isActive: Bool
    let color: Color

    var body: some View {
        Canvas { context, size in
            let left = 4.0
            let right = size.width - 4
            let top = 10.0
            let bottom = size.height - 7
            let cup = Path { path in
                path.move(to: CGPoint(x: left, y: top))
                path.addLine(to: CGPoint(x: right, y: top))
                path.addLine(to: CGPoint(x: right - 5, y: bottom - 3))
                path.addQuadCurve(to: CGPoint(x: right - 9, y: bottom), control: CGPoint(x: right - 6, y: bottom))
                path.addLine(to: CGPoint(x: left + 9, y: bottom))
                path.addQuadCurve(to: CGPoint(x: left + 5, y: bottom - 3), control: CGPoint(x: left + 6, y: bottom))
                path.closeSubpath()
            }
            context.fill(cup, with: .color(Theme.canvas))
            if isActive {
                let surface = top + (bottom - top) * 0.48
                let liquid = Path { path in
                    path.move(to: CGPoint(x: left, y: surface))
                    path.addQuadCurve(to: CGPoint(x: right, y: surface),
                                      control: CGPoint(x: size.width / 2, y: surface + 4))
                    path.addLine(to: CGPoint(x: right, y: bottom))
                    path.addLine(to: CGPoint(x: left, y: bottom))
                    path.closeSubpath()
                }
                var contents = context
                contents.clip(to: cup)
                contents.fill(liquid, with: .linearGradient(
                    Gradient(colors: [color.opacity(0.88), color.opacity(0.52)]),
                    startPoint: CGPoint(x: 0, y: surface), endPoint: CGPoint(x: 0, y: bottom)
                ))
            }

            let rim = isActive ? color : Theme.muted.opacity(0.58)
            context.stroke(cup, with: .color(rim), style: StrokeStyle(lineWidth: 1.35, lineJoin: .round))
            var marks = Path()
            marks.move(to: CGPoint(x: left - 2, y: top))
            marks.addLine(to: CGPoint(x: right + 2, y: top))
            for mark in 0..<3 {
                let y = top + 8 + Double(mark) * 6
                marks.move(to: CGPoint(x: 13, y: y))
                marks.addLine(to: CGPoint(x: mark.isMultiple(of: 2) ? 20 : 17, y: y))
            }
            context.stroke(marks, with: .color(rim), style: StrokeStyle(lineWidth: 1.15, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}
