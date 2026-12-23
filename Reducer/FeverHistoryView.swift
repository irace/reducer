import SwiftUI

struct HistorySheet: View {
    @Environment(\.calendar) private var calendar
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Fever.ID] = []
    @State private var deletedFevers: [Fever] = []

    let store: FeverStore
    let childID: Child.ID

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let child = store.child(childID), !child.fevers.isEmpty {
                    history(for: child)
                } else {
                    ContentUnavailableView {
                        Label("No fever sessions yet", systemImage: "clock.arrow.circlepath")
                    } description: {
                        Text("Fever sessions will appear here after you start one.")
                    }
                }
            }
            .navigationTitle("Fever history")
            .navigationSubtitle(store.child(childID)?.name ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Fever.ID.self) { feverID in
                FeverDetailView(store: store, childID: childID, feverID: feverID)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if path.isEmpty, let deleted = deletedFevers.last {
                HStack {
                    Text("Fever deleted")
                    Spacer()
                    Button("Undo") {
                        if store.restoreFever(deleted, of: childID) { deletedFevers.removeLast() }
                    }
                    .fontWeight(.semibold)
                    .frame(minHeight: 44)
                }
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 16)
                .tile(radius: 14)
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            }
        }
        .storeErrors(store, enabled: path.isEmpty)
    }

    private func history(for child: Child) -> some View {
        let years = child.feverHistoryByYear(calendar: calendar)

        return List {
            if let active = child.activeFever {
                Section("In progress") {
                    sessionLink(active, child: child)
                }
            }
            ForEach(years.keys.sorted(by: >), id: \.self) { year in
                Section {
                    ForEach(years[year] ?? []) { fever in
                        sessionLink(fever, child: child)
                    }
                } header: {
                    Text(year, format: .dateTime.year())
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Theme.canvas.ignoresSafeArea())
    }

    private func sessionLink(_ fever: Fever, child: Child) -> some View {
        NavigationLink(value: fever.id) {
            FeverHistoryRow(fever: fever, unit: store.data.temperatureUnit)
        }
        .listRowBackground(Theme.surface)
        .swipeActions(allowsFullSwipe: true) {
            Button("Delete", systemImage: "trash", role: .destructive) {
                if let current = store.child(child.id)?.fevers.first(where: { $0.id == fever.id }),
                   store.deleteFever(current.id, of: child.id) {
                    deletedFevers.append(current)
                }
            }
        }
    }
}

struct FeverHistoryRow: View {
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var typeSize

    let fever: Fever
    let unit: TemperatureUnit

    private var dateRange: String {
        let start = fever.effectiveStart
        guard let end = fever.endedAt, end > start, !calendar.isDate(start, inSameDayAs: end) else {
            return start.formatted(.dateTime.month(.wide).day())
        }
        let range = start..<end
        let sameYear = calendar.isDate(start, equalTo: end, toGranularity: .year)
        return sameYear
            ? range.formatted(.interval.month(.abbreviated).day())
            : range.formatted(.interval.month(.abbreviated).day().year())
    }

    var body: some View {
        let summary = FeverSummary(entries: fever.entries)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 14))

        VStack(alignment: .leading, spacing: 7) {
            Text(dateRange).font(.headline).foregroundStyle(Theme.ink)
            layout {
                if let end = fever.endedAt {
                    let duration = fever.durationText(at: end)
                    Label(duration, systemImage: "clock")
                        .accessibilityLabel("Duration \(duration)")
                }
                if let peak = summary.peak {
                    Label("Peak \(unit.formattedReading(celsius: peak.celsius))", systemImage: "thermometer.medium")
                } else {
                    Label("No temperatures", systemImage: "thermometer.medium")
                }
            }
            .font(.subheadline)
            .foregroundStyle(Theme.muted)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

struct FeverDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var editContext: EntryContext?
    @State private var editingTimes = false
    @State private var entryToDelete: FeverEntry?
    @State private var feverToDelete: FeverRemoval?

    let store: FeverStore
    let childID: Child.ID
    let feverID: Fever.ID

    private var fever: Fever? { store.child(childID)?.fevers.first { $0.id == feverID } }

    var body: some View {
        List {
            if let fever {
                let birthday = store.child(childID)?.birthday
                FeverSummaryCard(fever: fever, unit: store.data.temperatureUnit)
                    .feverListRow(top: 18, bottom: 18)
                TemperatureCard(entries: fever.entries, unit: store.data.temperatureUnit, birthday: birthday)
                    .feverListRow(bottom: 18)
                Text("Log")
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .feverListRow(bottom: 9)
                FeverLogRows(entries: fever.entries, unit: store.data.temperatureUnit, birthday: birthday) { entry in
                    let kind: LogKind = if case .temperature = entry.details { .temperature } else { .medicine }
                    editContext = EntryContext(childID: childID, feverID: feverID, kind: kind, entry: entry)
                } delete: { entryToDelete = $0 }
            }
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, 20, for: .scrollContent)
        .foregroundStyle(Theme.ink)
        .background(Theme.canvas.ignoresSafeArea())
        .navigationTitle(fever?.endedAt == nil ? "Fever in progress" : "Fever details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let fever {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Edit fever times", systemImage: "calendar.badge.clock") { editingTimes = true }
                        Button("Delete fever", systemImage: "trash", role: .destructive) {
                            feverToDelete = FeverRemoval(fever, childID: childID)
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .accessibilityLabel("Fever options")
                    }
                }
            }
        }
        .sheet(item: $editContext) { EntrySheet(store: store, context: $0).tint(Theme.ink) }
        .sheet(isPresented: $editingTimes) {
            if let fever { FeverTimesSheet(store: store, childID: childID, fever: fever).tint(Theme.ink) }
        }
        .confirmationDialog(
            "Delete this entry?",
            isPresented: Binding(get: { entryToDelete != nil }, set: { if !$0 { entryToDelete = nil } }),
            presenting: entryToDelete
        ) { entry in
            Button("Delete entry", role: .destructive) {
                store.deleteEntry(entry, in: feverID, of: childID)
            }
        } message: { _ in
            Text("Deleting a medicine entry also recalculates its timers.")
        }
        .confirmFeverRemoval($feverToDelete) { removal in
            guard fever == removal.original else {
                store.errorMessage = "This fever changed. Review the log before deleting."
                return
            }
            if store.deleteFever(removal.feverID, of: removal.childID) { dismiss() }
        }
        .storeErrors(store, enabled: editContext == nil && !editingTimes)
    }
}

private struct FeverSummaryCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    let fever: Fever
    let unit: TemperatureUnit

    var body: some View {
        let summary = FeverSummary(entries: fever.entries)
        let start = fever.effectiveStart
        let metrics = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 14))

        VStack(alignment: .leading, spacing: 15) {
            metrics {
                metric("DURATION") {
                    if let end = fever.endedAt {
                        metricValue(fever.durationText(at: end))
                    } else {
                        TimelineView(.periodic(from: start, by: 60)) { context in
                            metricValue(fever.durationText(at: context.date))
                        }
                        .id(start)
                    }
                }
                metric("PEAK TEMPERATURE") {
                    if let peak = summary.peak {
                        metricValue(unit.formattedReading(celsius: peak.celsius))
                        Text(peak.time, format: .dateTime.month(.abbreviated).day().hour().minute())
                            .font(.caption)
                            .foregroundStyle(Theme.muted)
                    } else {
                        Text("No readings")
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }
            Divider().overlay(.white.opacity(0.13))
            VStack(alignment: .leading, spacing: 8) {
                LabeledContent("Started", value: timestamp(start))
                LabeledContent("Ended", value: fever.endedAt.map(timestamp) ?? "In progress")
                LabeledContent("Temperature readings", value: summary.readingCount.formatted())
                LabeledContent("Doses logged", value: summary.doseCount.formatted())
            }
            .font(.subheadline)
            .foregroundStyle(Theme.ink)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Theme.ink)
        .tile()
    }

    private func metric<Content: View>(
        _ title: String, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionLabel(title: title)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func metricValue(_ value: String) -> some View {
        Text(value)
            .font(.system(.title2, design: .rounded, weight: .bold))
            .monospacedDigit()
    }

    private func timestamp(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day().year().hour().minute())
    }
}

struct FeverTimesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var start: Date
    @State private var end: Date

    let store: FeverStore
    let childID: Child.ID
    @State private var fever: Fever

    init(store: FeverStore, childID: Child.ID, fever: Fever) {
        self.store = store
        self.childID = childID
        _fever = State(initialValue: fever)
        _start = State(initialValue: fever.startedAt)
        _end = State(initialValue: fever.endedAt ?? .now)
    }

    private var endIsValid: Bool { fever.endedAt == nil || end >= start }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Started", selection: $start, in: ...Date.now)
                    if fever.endedAt != nil {
                        DatePicker("Ended", selection: $end, in: ...Date.now)
                    }
                } footer: {
                    if endIsValid {
                        Text("Duration includes any temperature readings recorded before the start time.")
                    } else {
                        Text("The end time must be on or after the start.")
                            .foregroundStyle(Theme.orange)
                    }
                }
            }
            .navigationTitle("Edit fever times")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let current = store.child(childID)?.fevers.first(where: { $0.id == fever.id }),
                              current.startedAt == fever.startedAt, current.endedAt == fever.endedAt else {
                            store.errorMessage = "This fever changed while you were editing. Close and reopen it."
                            return
                        }
                        let finish = fever.endedAt == nil ? nil : end
                        if store.updateFeverTimes(fever.id, of: childID, startedAt: start, endedAt: finish) {
                            dismiss()
                        }
                    }
                    .disabled(!endIsValid)
                }
            }
        }
        .storeErrors(store)
    }
}

struct FeverRemoval {
    let original: Fever
    var feverID: Fever.ID { original.id }
    let childID: Child.ID
    let hasDoses: Bool

    init(_ fever: Fever, childID: Child.ID) {
        self.original = fever
        self.childID = childID
        hasDoses = fever.entries.contains { if case .dose = $0.details { true } else { false } }
    }
}

extension View {
    func confirmFeverRemoval(_ pending: Binding<FeverRemoval?>, onDelete: @escaping (FeverRemoval) -> Void) -> some View {
        confirmationDialog(
            "Delete this fever?",
            isPresented: Binding(
                get: { pending.wrappedValue != nil },
                set: { if !$0 { pending.wrappedValue = nil } }
            ),
            titleVisibility: .visible,
            presenting: pending.wrappedValue
        ) { fever in
            Button("Delete fever", role: .destructive) { onDelete(fever) }
        } message: { fever in
            if fever.hasDoses {
                Text("This permanently removes every entry for this fever. Medicine timers will be recalculated from the remaining doses.")
            } else {
                Text("This permanently removes this fever and every entry in it.")
            }
        }
    }
}

