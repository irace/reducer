import SwiftUI

struct EntryContext: Identifiable {
    var childID: Child.ID
    var feverID: Fever.ID
    var kind: LogKind
    var entry: FeverEntry?
    var prefilledMedicine: Medicine?
    var id = UUID()
}

struct DashboardView: View {
    @Environment(\.calendar) private var calendar
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var routes = AppRoutes.shared
    @State private var selectedID: Child.ID?
    @State private var sheet: Sheet?
    @State private var pendingSheet: Sheet?
    @State private var endingFever: EndRequest?
    @State private var entryToDelete: EntryContext?

    let store: FeverStore
    let timers: SystemTimers

    private struct EndRequest {
        var childID: Child.ID
        var feverID: Fever.ID
    }

    private enum Sheet: Identifiable {
        case settings
        case feverDetail(Child.ID, Fever.ID)
        case feverTimes(Child.ID, Fever.ID)
        case entry(EntryContext)
        case chooseChild(LogKind)

        var id: String {
            switch self {
            case .settings: "settings"
            case .feverDetail(_, let id): "fever-detail-\(id)"
            case .feverTimes(_, let id): "fever-times-\(id)"
            case .entry(let context): "entry-\(context.id)"
            case .chooseChild(let kind): "choose-\(kind.rawValue)"
            }
        }
    }

    private var selected: Child? {
        selectedID.flatMap(store.child) ?? store.data.children.first
    }

    var body: some View {
        List {
            header.feverListRow(top: 14)
            if store.loadFailed {
                ContentUnavailableView {
                    Label("Fever log unavailable", systemImage: "exclamationmark.circle")
                } description: {
                    Text("Reducer couldn’t open the saved log.")
                } actions: {
                    Button("Try again", action: store.reload).buttonStyle(.bordered)
                }
                .feverListRow()
            } else if let selected {
                if store.data.cloudLogs[selected.id] != nil {
                    CloudStatus(store: store, child: selected)
                        .feverListRow()
                }
                childDashboard(selected)
            } else {
                welcome.feverListRow()
            }
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, 20, for: .scrollContent)
        .background(Theme.canvas.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .tint(Theme.ink)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let child = selected, let fever = child.activeFever, !store.loadFailed {
                actionBar(child, fever: fever)
            }
        }
        .sheet(item: $sheet, onDismiss: presentPendingSheet) { sheet in
            sheetContent(sheet).tint(Theme.ink)
        }
        .confirmationDialog(
            "End this fever?",
            isPresented: Binding(get: { endingFever != nil }, set: { if !$0 { endingFever = nil } }),
            titleVisibility: .visible,
            presenting: endingFever
        ) { request in
            Button("End") {
                if store.child(request.childID)?.activeFever?.id == request.feverID {
                    store.updateFever(request.feverID, of: request.childID) { $0.endedAt = .now }
                }
            }
        } message: { _ in
            Text("Reducer saves the history and stops alerts for this session.")
        }
        .confirmationDialog(
            "Delete this entry?",
            isPresented: Binding(get: { entryToDelete != nil }, set: { if !$0 { entryToDelete = nil } }),
            presenting: entryToDelete
        ) { context in
            Button("Delete entry", role: .destructive) {
                if let entry = context.entry {
                    store.deleteEntry(entry, in: context.feverID, of: context.childID)
                }
            }
        } message: { _ in
            Text("Deleting a medicine entry also recalculates its timers.")
        }
        .storeErrors(store, enabled: sheet == nil)
        .onChange(of: routes.request, initial: true) { _, request in
            guard let request, !store.loadFailed else { return }
            routes.request = nil
            handle(request.destination)
        }
        .onChange(of: store.loadFailed) { _, failed in
            if !failed, let request = routes.request {
                routes.request = nil
                handle(request.destination)
            }
        }
        .onChange(of: store.data, initial: true) { _, data in
            if !store.loadFailed { timers.synchronize(data) }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await store.cloud.refresh(store)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, !store.loadFailed { timers.synchronize(store.data) }
        }
        .onOpenURL { url in
            guard url.scheme == "reducer", url.host == "child",
                  let id = UUID(uuidString: url.lastPathComponent) else { return }
            routes.openChild(id)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            if let selected, !store.loadFailed {
                familyPicker(selected)
            } else {
                Spacer()
            }
            Button {
                sheet = .settings
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .tile(radius: 15)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
            .disabled(store.loadFailed)
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Log")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text("Add a child in Settings to start logging temperatures and medicine.")
                .foregroundStyle(Theme.muted)
        }
        .padding(21)
        .frame(maxWidth: .infinity, alignment: .leading)
        .tile()
    }

    private func familyPicker(_ selected: Child) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 7) {
                    ForEach(store.data.children) { child in
                        let isSelected = selected.id == child.id
                        Button {
                            selectedID = child.id
                        } label: {
                            HStack(spacing: 7) {
                                Text(child.name)
                                    .font(.subheadline.weight(isSelected ? .bold : .semibold))
                                    .lineLimit(1)
                                if !isSelected && child.activeFever != nil {
                                    Circle()
                                        .fill(Theme.muted)
                                        .frame(width: 6, height: 6)
                                        .accessibilityHidden(true)
                                }
                            }
                            .padding(.horizontal, 13)
                            .frame(minWidth: 44, minHeight: 44)
                            .foregroundStyle(isSelected ? Theme.canvas : Theme.ink)
                            .background(isSelected ? Theme.ink : Theme.surface, in: .capsule)
                            .overlay(Capsule().strokeBorder(isSelected ? .clear : Theme.line))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                        .accessibilityValue(child.activeFever == nil ? "No active fever" : "Active fever")
                        .id(child.id)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .onChange(of: selected.id, initial: true) { _, childID in
                proxy.scrollTo(childID, anchor: .center)
            }
        }
    }

    @ViewBuilder
    private func childDashboard(_ child: Child) -> some View {
        if let fever = child.activeFever {
            let start = fever.effectiveStart
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Fever in progress")
                        .font(.system(.title, design: .rounded, weight: .bold))
                        .tracking(-0.7)
                        .accessibilityAddTraits(.isHeader)
                    Button {
                        sheet = .feverTimes(child.id, fever.id)
                    } label: {
                        TimelineView(.periodic(from: start, by: 60)) { timeline in
                            Label(fever.durationText(at: timeline.date, width: .wide), systemImage: "pencil")
                                .font(.subheadline)
                                .foregroundStyle(Theme.muted)
                        }
                        .id(start)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Edit fever times")
                }
                Spacer(minLength: 0)
                Button {
                    endingFever = EndRequest(childID: child.id, feverID: fever.id)
                } label: {
                    Text("End")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 11)
                        .frame(minHeight: 44)
                        .tile(radius: 14)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("End fever")
                .accessibilityHint("Save the current session")
            }
            .feverListRow()
            TemperatureCard(entries: fever.entries, unit: store.data.temperatureUnit, birthday: child.birthday)
                .feverListRow()
            MedicineTimersCard(doses: child.doses, stagger: store.data.stagger) { medicine in
                sheet = .entry(EntryContext(childID: child.id, feverID: fever.id, kind: .medicine,
                                            prefilledMedicine: medicine))
            }
            .feverListRow()
            feverLog(child, fever: fever)
        } else {
            Text("Log")
                .font(.system(.title, design: .rounded, weight: .bold))
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .feverListRow()
            Button {
                _ = startFever(for: child.id)
            } label: {
                Label("Start a fever", systemImage: "plus")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(16)
                    .foregroundStyle(Theme.canvas)
                    .background(Theme.ink, in: .rect(cornerRadius: 18))
            }
            .buttonStyle(.plain)
            .feverListRow()
            pastFevers(child)
        }
    }

    @ViewBuilder
    private func pastFevers(_ child: Child) -> some View {
        let years = child.feverHistoryByYear(calendar: calendar)
        if !years.isEmpty {
            Text("Fever history")
                .font(.system(.title2, design: .rounded, weight: .bold))
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .feverListRow(bottom: 4)
            ForEach(years.keys.sorted(by: >), id: \.self) { year in
                Text(year, format: .dateTime.year())
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.muted)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .feverListRow(top: 8, bottom: 8)
                ForEach(years[year] ?? []) { fever in
                    Button {
                        sheet = .feverDetail(child.id, fever.id)
                    } label: {
                        HStack {
                            FeverHistoryRow(fever: fever, unit: store.data.temperatureUnit)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(Theme.muted)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .tile(radius: 18)
                    }
                    .buttonStyle(.plain)
                    .feverListRow(bottom: 10)
                }
            }
        }
    }

    @ViewBuilder
    private func feverLog(_ child: Child, fever: Fever) -> some View {
        Text("Log")
            .font(.system(.title2, design: .rounded, weight: .bold))
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
            .feverListRow(bottom: 9)
        FeverLogRows(entries: fever.entries, unit: store.data.temperatureUnit, birthday: child.birthday) { entry in
            sheet = .entry(context(child.id, fever.id, entry: entry))
        } delete: { entry in
            entryToDelete = context(child.id, fever.id, entry: entry)
        }
    }

    private func actionBar(_ child: Child, fever: Fever) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 6))
            : AnyLayout(HStackLayout(spacing: 9))
        return layout {
            action(.temperature, child: child, fever: fever)
            action(.medicine, child: child, fever: fever)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private func action(_ kind: LogKind, child: Child, fever: Fever) -> some View {
        Button {
            sheet = .entry(EntryContext(childID: child.id, feverID: fever.id, kind: kind))
        } label: {
            Label(kind == .temperature ? "Temperature" : "Medicine", systemImage: kind.icon)
                .font(.subheadline.weight(.bold))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 7)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(Theme.ink)
                .tile(radius: 16)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(kind.title)
    }

    @ViewBuilder
    private func sheetContent(_ sheet: Sheet) -> some View {
        switch sheet {
        case .settings:
            SettingsSheet(store: store, timers: timers, selectedID: $selectedID)
        case .feverDetail(let childID, let feverID):
            NavigationStack {
                FeverDetailView(store: store, childID: childID, feverID: feverID)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Done") { self.sheet = nil } }
                    }
            }
        case .feverTimes(let childID, let feverID):
            if let fever = store.child(childID)?.fevers.first(where: { $0.id == feverID }) {
                FeverTimesSheet(store: store, childID: childID, fever: fever)
            }
        case .entry(let context):
            EntrySheet(store: store, context: context)
        case .chooseChild(let kind):
            NavigationStack {
                List {
                    let children = store.data.children
                    if children.isEmpty {
                        Button("Add a child in Settings", systemImage: "gearshape") { switchSheet(to: .settings) }
                    }
                    ForEach(children) { child in
                        Button {
                            selectedID = child.id
                            if let fever = child.activeFever ?? startFever(for: child.id) {
                                switchSheet(to: .entry(EntryContext(childID: child.id, feverID: fever.id, kind: kind)))
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(child.name)
                                if child.activeFever == nil {
                                    Text("Start a fever session").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .navigationTitle(kind.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { self.sheet = nil } }
                }
            }
            .storeErrors(store)
        }
    }

    private func startFever(for childID: Child.ID) -> Fever? {
        guard let child = store.child(childID) else { return nil }
        if let fever = child.activeFever { return fever }
        let fever = Fever()
        return store.updateChild(childID, { $0.fevers.append(fever) }) ? fever : nil
    }

    private func context(_ child: Child.ID, _ fever: Fever.ID, entry: FeverEntry) -> EntryContext {
        let kind: LogKind = if case .temperature = entry.details { .temperature } else { .medicine }
        return EntryContext(childID: child, feverID: fever, kind: kind, entry: entry)
    }

    private func handle(_ destination: AppRoutes.Destination) {
        switch destination {
        case .child(let id):
            guard store.child(id) != nil else { return }
            selectedID = id
        case .log(let kind):
            let active = store.data.children.filter { $0.activeFever != nil }
            if active.count == 1, let child = active.first, let fever = child.activeFever {
                selectedID = child.id
                switchSheet(to: .entry(EntryContext(childID: child.id, feverID: fever.id, kind: kind)))
            } else {
                switchSheet(to: .chooseChild(kind))
            }
        }
    }

    private func switchSheet(to next: Sheet) {
        if sheet == nil {
            sheet = next
        } else {
            pendingSheet = next
            sheet = nil
        }
    }

    private func presentPendingSheet() {
        if let pendingSheet {
            sheet = pendingSheet
            self.pendingSheet = nil
        }
    }
}
