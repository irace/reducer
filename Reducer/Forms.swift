import SwiftUI
import UIKit

private func positiveNumber(_ text: String) -> Double? {
    let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let separator = Locale.current.decimalSeparator ?? "."
    var normalized = ""
    for character in input {
        if String(character) == separator {
            normalized.append(".")
        } else if let digit = character.wholeNumberValue, (0...9).contains(digit) {
            normalized.append(String(digit))
        } else {
            return nil
        }
    }
    guard let value = Double(normalized), value.isFinite, value > 0 else { return nil }
    return value
}

enum SettingsRoute: Hashable {
    case child(Child.ID)
    case fever(Child.ID, Fever.ID)
}

private struct ProfileForm: View {
    @State private var deletedFevers: [Fever] = []
    let isCurrent: Bool
    @Environment(\.dismiss) private var dismiss
    @FocusState private var editingNumber: Bool
    @State private var name: String
    @State private var birthday: Date
    @State private var hasBirthday: Bool
    @State private var weight: String
    @State private var unit: WeightUnit

    let store: FeverStore
    @State private var child: Child?
    let onSave: (Child.ID) -> Void

    init(store: FeverStore, child: Child?, isCurrent: Bool = true, onSave: @escaping (Child.ID) -> Void) {
        self.store = store
        self.isCurrent = isCurrent
        _child = State(initialValue: child)
        self.onSave = onSave
        _name = State(initialValue: child?.name ?? "")
        _birthday = State(initialValue: child?.birthday?.date ?? .now)
        _hasBirthday = State(initialValue: child?.birthday != nil)
        _weight = State(initialValue: child?.weight.value.formatted(.number.grouping(.never).precision(.fractionLength(0...6))) ?? "")
        _unit = State(initialValue: child?.weight.unit ?? (Locale.current.measurementSystem == .us ? .pounds : .kilograms))
    }

    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section("Child") {
                TextField("Name", text: $name)
                    .textContentType(.givenName)
                Toggle("Add date of birth", isOn: $hasBirthday)
                    .tint(.blue)
                if hasBirthday {
                    DatePicker("Date of birth", selection: $birthday, in: ...Date.now, displayedComponents: .date)
                }
            }
            Section {
                Picker("Weight unit", selection: $unit) {
                    ForEach(WeightUnit.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: unit) { _, _ in weight = "" }
                TextField("Weight (\(unit.rawValue))", text: $weight)
                    .keyboardType(.decimalPad)
                    .focused($editingNumber)
            } header: {
                Text("Current weight")
            } footer: {
                if child == nil, store.data.familyZone != nil {
                    Text("This child and future entries will sync with everyone in the family log.")
                }
                Text("Reducer uses weight and date of birth to check the children’s medicine labels.")
            }
            if let id = child?.id, let current = store.child(id) {
                FeverHistorySections(store: store, child: current, deletedFevers: $deletedFevers)
            }
        }
        .navigationTitle(child?.name ?? "Add a child")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if child == nil {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .disabled(cleanName.isEmpty || positiveNumber(weight) == nil)
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { editingNumber = false }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let id = child?.id, let deleted = deletedFevers.last {
                HStack {
                    Text("Fever deleted")
                    Spacer()
                    Button("Undo") {
                        if store.restoreFever(deleted, of: id) { deletedFevers.removeLast() }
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
        .storeErrors(store, enabled: isCurrent)
    }

    private func save() {
        guard let value = positiveNumber(weight), !cleanName.isEmpty else { return }
        let birthDate = hasBirthday ? Birthday(birthday) : nil
        let weight = Weight(value: value, unit: unit)
        if let child {
            guard let current = store.child(child.id), current.name == child.name,
                  current.weight == child.weight, current.birthday == child.birthday else {
                store.errorMessage = "This profile changed while you were editing. Close and reopen it."
                return
            }
            if store.updateChild(child.id, {
                $0.name = cleanName
                $0.birthday = birthDate
                $0.weight = weight
            }) {
                onSave(child.id)
                dismiss()
            }
        } else {
            let child = Child(name: cleanName, birthday: birthDate, weight: weight)
            if store.save({ $0.children.append(child) }) {
                onSave(child.id)
                dismiss()
            }
        }
    }
}

struct EntrySheet: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var editingNumber: Bool
    @State private var time: Date
    @State private var useCurrentTime: Bool
    @State private var reading = ""
    @State private var unit: TemperatureUnit
    @State private var method: TemperatureMethod = .unspecified
    @State private var medicine: Medicine?
    @State private var amount = ""
    @State private var doseUnit: DoseUnit = .milliliters
    @State private var matchedBottle = false
    @State private var pendingEntry: FeverEntry?
    @State private var warning: String?

    let store: FeverStore
    let context: EntryContext

    init(store: FeverStore, context: EntryContext) {
        self.store = store
        self.context = context
        let temperatureUnit = store.data.temperatureUnit
        _unit = State(initialValue: temperatureUnit)
        _time = State(initialValue: context.entry?.time ?? .now)
        _useCurrentTime = State(initialValue: context.entry == nil)
        _medicine = State(initialValue: context.prefilledMedicine)
        if let entry = context.entry {
            switch entry.details {
            case let .temperature(celsius, method):
                _reading = State(initialValue: temperatureUnit.reading(fromCelsius: celsius)
                    .formatted(.number.grouping(.never).precision(.fractionLength(1...3))))
                _method = State(initialValue: method)
            case let .dose(medicine, amount):
                _medicine = State(initialValue: medicine)
                _amount = State(initialValue: amount?.value.formatted(
                    .number.grouping(.never).precision(.fractionLength(0...6))
                ) ?? "")
                _doseUnit = State(initialValue: amount?.unit ?? .milliliters)
                _matchedBottle = State(initialValue: amount?.labelStrengthMGPerFiveML == medicine.milligramsPerFiveML)
            }
        }
    }

    private var child: Child? { store.child(context.childID) }
    private var fever: Fever? { child?.fevers.first { $0.id == context.feverID } }
    private var recordedTime: Date { useCurrentTime ? .now : time }

    private var validReading: Double? {
        guard let value = positiveNumber(reading) else { return nil }
        let celsius = unit.celsius(from: value)
        return (25...50).contains(celsius) ? celsius : nil
    }

    private var hasAmount: Bool { !amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var canSave: Bool {
        guard fever != nil, recordedTime <= Date.now else { return false }
        if context.kind == .temperature { return validReading != nil }
        return medicine != nil && (!hasAmount || positiveNumber(amount) != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let child {
                    Section {
                        Label(child.name, systemImage: "person.crop.circle")
                    }
                    if context.kind == .medicine, store.data.cloudLogs[child.id] != nil {
                        Section {
                            CloudStatus(store: store, child: child)
                            Text("Another phone may have unsynced doses. Confirm the last dose with the other caregiver.")
                                .font(.footnote)
                        }
                    }
                    if context.kind == .temperature {
                        temperatureFields
                    } else {
                        medicineFields(child)
                    }
                    timeFields
                }
            }
            .navigationTitle(context.entry == nil ? context.kind.title : "Edit entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: validate).disabled(!canSave)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { editingNumber = false }
                }
            }
        }
        .task {
            if store.data.cloudLogs[context.childID] != nil { await store.cloud.refresh(store) }
        }
        .defaultFocus($editingNumber, context.kind == .temperature)
        .confirmationDialog(
            "This dose falls inside a waiting interval",
            isPresented: Binding(get: { pendingEntry != nil }, set: { if !$0 { pendingEntry = nil } }),
            titleVisibility: .visible,
            presenting: pendingEntry
        ) { entry in
            Button("Save dose already given") { save(entry) }
        } message: { _ in
            Text(warning ?? "")
        }
        .storeErrors(store)
    }

    private var temperatureFields: some View {
        Section {
            TextField("Temperature", text: $reading)
                .keyboardType(.decimalPad)
                .focused($editingNumber)
            Picker("Temperature unit", selection: $unit) {
                ForEach(TemperatureUnit.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Method", selection: $method) {
                ForEach(TemperatureMethod.allCases) { Text($0.rawValue).tag($0) }
            }
        } footer: {
            if !reading.isEmpty && validReading == nil {
                Text("Check the number and temperature unit.").foregroundStyle(Theme.orange)
            }
        }
    }

    @ViewBuilder
    private func medicineFields(_ child: Child) -> some View {
        Section("Medicine") {
            ForEach(Medicine.allCases) { option in
                Button {
                    guard medicine != option else { return }
                    medicine = option
                    matchedBottle = false
                    amount = ""
                    doseUnit = .milliliters
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(option.name).font(.headline).foregroundStyle(Theme.ink)
                            Text(option.ingredient).font(.subheadline).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Image(systemName: medicine == option ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(option.timerColor)
                            .accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(medicine == option ? .isSelected : [])
            }
        }

        if let medicine {
            if let warning = timingWarning(medicine, at: recordedTime) {
                Section {
                    Label(warning, systemImage: "clock.badge.exclamationmark")
                        .foregroundStyle(Theme.orange)
                }
            }

            Section("U.S. label lookup") {
                LabeledContent("Bottle") {
                    Text("Children’s \(medicine.name) oral suspension\n\(medicine.concentration)")
                        .multilineTextAlignment(.trailing)
                }
                if let reference = MedicationRules.labelAmount(for: child, at: recordedTime) {
                    Toggle("My bottle matches", isOn: $matchedBottle)
                        .tint(.blue)
                        .onChange(of: matchedBottle) { _, _ in amount = "" }
                    if matchedBottle {
                        let display = reference.formatted(.number)
                        LabeledContent("Label amount", value: "\(display) mL")
                            .fontWeight(.semibold)
                        LabeledContent("Saved weight", value: "\(child.weight.value.formatted()) \(child.weight.unit.rawValue)")
                        Button("Use \(display) mL in log") {
                            doseUnit = .milliliters
                            amount = display
                        }
                        .tint(.blue)
                    }
                } else {
                    Text(child.birthday == nil
                         ? "Add a date of birth in the child’s profile to check this label."
                         : "This lookup covers ages 2–11 and 24–95 lb. Ask your child’s clinician or pharmacist about the right product and amount.")
                        .foregroundStyle(.secondary)
                }
                Link("Read \(medicine.name) Drug Facts", destination: medicine.drugFacts)
                    .tint(.blue)
            }

            Section {
                TextField("Amount given (optional)", text: $amount)
                    .keyboardType(.decimalPad)
                    .focused($editingNumber)
                Picker("Dose unit", selection: $doseUnit) {
                    ForEach(DoseUnit.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Amount given")
            } footer: {
                Text("Follow your bottle’s directions or your clinician’s instructions. Check other medicines for the same active ingredient.")
            }
        }
    }

    private var timeFields: some View {
        Section("Time") {
            if context.entry == nil {
                Toggle("Use current time", isOn: $useCurrentTime)
                    .tint(.blue)
                    .onChange(of: useCurrentTime) { _, current in if !current { time = .now } }
            }
            if !useCurrentTime {
                let limit = max(fever?.endedAt ?? .now, context.entry?.time ?? .distantPast)
                DatePicker(context.kind == .temperature ? "Measured at" : "Given at",
                           selection: $time, in: ...limit)
            }
        }
    }

    private func timingWarning(_ medicine: Medicine, at date: Date) -> String? {
        guard let child else { return nil }
        guard let window = MedicationRules.window(
            for: medicine, doses: child.doses(excluding: context.entry?.id), at: date, stagger: store.data.stagger
        ), window.end > date else { return nil }

        let ends = window.end.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        return "\(window.limit.title) for \(medicine.name) ends \(ends), based on the doses already in Reducer."
    }

    private func validate() {
        guard canSave else { return }
        let time = recordedTime
        let id = context.entry?.id ?? UUID()
        if let reading = validReading, context.kind == .temperature {
            save(FeverEntry(id: id, time: time, details: .temperature(celsius: reading, method: method)))
        } else if let medicine, context.kind == .medicine {
            let recorded = positiveNumber(amount).map {
                DoseAmount(value: $0, unit: doseUnit,
                           labelStrengthMGPerFiveML: matchedBottle ? medicine.milligramsPerFiveML : nil)
            }
            let entry = FeverEntry(id: id, time: time, details: .dose(medicine: medicine, amount: recorded))
            if let timing = timingWarning(medicine, at: time) {
                warning = timing
                pendingEntry = entry
            } else {
                save(entry)
            }
        }
    }

    private func save(_ entry: FeverEntry) {
        if let original = context.entry, fever?.entries.first(where: { $0.id == original.id }) != original {
            store.errorMessage = "This entry changed while you were editing. Close and reopen it."
            return
        }
        let preference = context.kind == .temperature && context.entry == nil ? unit : nil
        if store.saveEntry(entry, in: context.feverID, of: context.childID, temperatureUnit: preference) {
            dismiss()
        }
    }
}

struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var requesting = false
    @State private var addingChild = false
    @State private var path: [SettingsRoute] = []

    let store: FeverStore
    let timers: SystemTimers
    @Binding var selectedID: Child.ID?

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Section("Children") {
                    ForEach(store.data.children) { child in
                        NavigationLink(value: SettingsRoute.child(child.id)) {
                            Label(child.name, systemImage: "person.crop.circle")
                            if store.data.familyZone != nil, store.data.cloudLogs[child.id] == nil {
                                Text("Only on this phone").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button("Add a child", systemImage: "person.badge.plus") { addingChild = true }
                }

                CloudSettings(store: store)

                Section {
                    Toggle("Three-hour stagger", isOn: Binding(
                        get: { store.data.stagger },
                        set: { stagger in store.save { $0.stagger = stagger } }
                    ))
                    .tint(.blue)
                } header: {
                    Text("Medication")
                } footer: {
                    Text("Applies to every child. Use the stagger only if your child’s clinician has advised alternating these medicines.")
                }

                Section {
                    Toggle("Timer notifications", isOn: Binding(
                        get: { store.data.notifications && timers.alertsAllowed },
                        set: changeAlerts
                    ))
                    .tint(.blue)
                    .disabled(requesting)
                    Toggle("Live Activities", isOn: Binding(
                        get: { store.data.liveActivities },
                        set: { value in store.save { $0.liveActivities = value } }
                    ))
                    .tint(.blue)
                    if timers.alertStatus == .denied || !timers.activitiesAllowed {
                        Button("Open iOS settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    }
                    if timers.alertFailed || timers.activityFailed {
                        Text("Some timers couldn’t appear outside the app. Check the countdowns in Reducer.")
                            .foregroundStyle(Theme.orange)
                    }
                } header: {
                    Text("Timer alerts")
                } footer: {
                    Text("Live Activities show your child’s name and medicine intervals on the Lock Screen. Alerts signal elapsed time. Check whether another dose is needed.")
                }

                Section {
                    Picker("Temperature", selection: Binding(
                        get: { store.data.temperatureUnit },
                        set: { unit in store.save { $0.temperatureUnit = unit } }
                    )) {
                        ForEach(TemperatureUnit.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Link("Ear temperature color guide",
                         destination: URL(string: "https://app.braunhealthcare.com/bfc/faqs/ThermoScan7manual.pdf#page=5")!)
                } header: {
                    Text("Display")
                } footer: {
                    Text("Ear readings use age-based colors when a date of birth is saved and the child was at least six months old.")
                }

                Section("Drug Facts") {
                    ForEach(Medicine.allCases) { medicine in
                        Link("Children’s \(medicine.name) · U.S. label", destination: medicine.drugFacts)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .child(let id):
                    if let child = store.child(id) {
                        ProfileForm(store: store, child: child, isCurrent: path.last == route) { _ in }
                    }
                case .fever(let childID, let feverID):
                    FeverDetailView(store: store, childID: childID, feverID: feverID)
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .sheet(isPresented: $addingChild) {
            NavigationStack {
                ProfileForm(store: store, child: nil) { selectedID = $0 }
            }
        }
        .storeErrors(store, enabled: path.isEmpty && !addingChild)
    }

    private func changeAlerts(_ enabled: Bool) {
        guard enabled else {
            store.save { $0.notifications = false }
            return
        }
        requesting = true
        Task {
            let granted = await timers.requestAlerts()
            if granted { store.save { $0.notifications = true } }
            requesting = false
        }
    }
}
