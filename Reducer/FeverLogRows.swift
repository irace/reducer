import SwiftUI

struct FeverLogRows: View {
    let entries: [FeverEntry]
    let unit: TemperatureUnit
    let birthday: Birthday?
    let edit: (FeverEntry) -> Void
    let delete: (FeverEntry) -> Void

    var body: some View {
        if entries.isEmpty {
            Text("Temperatures and doses will appear here.")
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .tile()
                .feverListRow(bottom: 0)
        } else {
            let ordered = entries.sorted { $0.time > $1.time }
            ForEach(ordered) { entry in
                logRow(entry)
                    .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                    .listRowSeparator(.hidden)
                    .listRowBackground(rowBackground(
                        first: entry.id == ordered.first?.id,
                        last: entry.id == ordered.last?.id
                    ))
                    .swipeActions(edge: .trailing) {
                        Button("Delete", systemImage: "trash") { delete(entry) }
                            .tint(.red)
                        Button("Edit", systemImage: "pencil") { edit(entry) }
                            .tint(.gray)
                    }
            }
        }
    }

    private func logRow(_ entry: FeverEntry) -> some View {
        let band = temperatureBand(for: entry)
        return Button {
            edit(entry)
        } label: {
            HStack(spacing: 11) {
                Image(systemName: icon(for: entry))
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(band?.color ?? color(for: entry))
                    .frame(width: 36, height: 36)
                    .background(Theme.canvas, in: .circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title(for: entry))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(band?.color ?? Theme.ink)
                    Text(entry.time, format: .dateTime.month(.abbreviated).day().hour().minute())
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(band?.title ?? "")
        .accessibilityHint("Edit entry")
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity)
    }

    private func rowBackground(first: Bool, last: Bool) -> some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: first ? 25 : 0,
            bottomLeadingRadius: last ? 25 : 0,
            bottomTrailingRadius: last ? 25 : 0,
            topTrailingRadius: first ? 25 : 0
        )
        return shape.fill(Theme.surface)
            .overlay { shape.strokeBorder(Theme.line, lineWidth: 0.65) }
            .padding(.horizontal, 20)
            .frame(maxWidth: 660)
            .frame(maxWidth: .infinity)
    }

    private func icon(for entry: FeverEntry) -> String {
        if case .temperature = entry.details { LogKind.temperature.icon } else { LogKind.medicine.icon }
    }

    private func color(for entry: FeverEntry) -> Color {
        if case let .dose(medicine, _) = entry.details { medicine.timerColor } else { Theme.muted }
    }

    private func temperatureBand(for entry: FeverEntry) -> EarTemperatureBand? {
        guard case let .temperature(celsius, method) = entry.details else { return nil }
        return EarTemperatureBand.classify(celsius: celsius, method: method, birthday: birthday, at: entry.time)
    }

    private func title(for entry: FeverEntry) -> String {
        switch entry.details {
        case let .temperature(celsius, method):
            let reading = unit.formattedReading(celsius: celsius)
            return method == .unspecified ? reading : "\(reading) · \(method.rawValue)"
        case let .dose(medicine, amount):
            guard let amount else { return medicine.name }
            let value = amount.value.formatted(.number.precision(.fractionLength(0...3)))
            let description = "\(medicine.name) · \(value) \(amount.unit.rawValue)"
            guard let strength = amount.labelStrengthMGPerFiveML else { return description }
            return "\(description) (\(strength) mg / 5 mL)"
        }
    }
}
