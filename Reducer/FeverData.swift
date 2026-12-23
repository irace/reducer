import Foundation

enum Medicine: String, CaseIterable, Codable, Identifiable, Sendable {
    case acetaminophen, ibuprofen

    var id: Self { self }
    var name: String { self == .acetaminophen ? "Tylenol" : "Motrin" }
    var ingredient: String { rawValue.capitalized }
    var minimumInterval: TimeInterval { self == .acetaminophen ? 4 * 3600 : 6 * 3600 }
    var doseLimit: Int { self == .acetaminophen ? 5 : 4 }
    var milligramsPerFiveML: Int { self == .acetaminophen ? 160 : 100 }
    var concentration: String { "\(milligramsPerFiveML) mg / 5 mL" }

    var drugFacts: URL {
        switch self {
        case .acetaminophen:
            URL(string: "https://dailymed.nlm.nih.gov/dailymed/drugInfo.cfm?setid=3162733b-9382-39f1-e063-6294a90ac420")!
        case .ibuprofen:
            URL(string: "https://dailymed.nlm.nih.gov/dailymed/drugInfo.cfm?setid=9e1cdef7-921f-4163-869c-6c062e31c5bb")!
        }
    }
}

enum WeightUnit: String, CaseIterable, Codable, Identifiable {
    case pounds = "lb"
    case kilograms = "kg"

    var id: Self { self }
}

struct Weight: Codable, Equatable {
    var value: Double
    var unit: WeightUnit

    var pounds: Double { unit == .pounds ? value : value / 0.45359237 }
}

struct Birthday: Codable, Equatable {
    var year: Int
    var month: Int
    var day: Int

    init(_ date: Date) {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        year = parts.year ?? 2000
        month = parts.month ?? 1
        day = parts.day ?? 1
    }

    var date: Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
    }

    func age(at date: Date) -> Int {
        Calendar(identifier: .gregorian).dateComponents([.year], from: self.date, to: date).year ?? -1
    }
}

enum TemperatureUnit: String, CaseIterable, Codable, Identifiable {
    case fahrenheit = "°F"
    case celsius = "°C"

    var id: Self { self }

    func celsius(from value: Double) -> Double {
        self == .celsius ? value : (value - 32) * 5 / 9
    }

    func reading(fromCelsius value: Double) -> Double {
        self == .celsius ? value : value * 9 / 5 + 32
    }

    func formattedReading(celsius: Double) -> String {
        let value = reading(fromCelsius: celsius).formatted(.number.precision(.fractionLength(1)))
        return "\(value)\(rawValue)"
    }
}

enum TemperatureMethod: String, CaseIterable, Codable, Identifiable {
    case unspecified = "Unspecified"
    case oral = "Oral"
    case ear = "Ear"
    case forehead = "Forehead"
    case underarm = "Underarm"
    case rectal = "Rectal"

    var id: Self { self }
}

enum EarTemperatureBand: Equatable {
    case normal, elevated, high

    var title: String {
        switch self {
        case .normal: "Normal ear range"
        case .elevated: "Elevated ear range"
        case .high: "High ear range"
        }
    }

    // Braun ThermoScan 7 Age Precision ranges, using the guide's Celsius scale.
    // The AAP recommends using ear thermometers from six months of age.
    static func classify(celsius: Double, method: TemperatureMethod, birthday: Birthday?, at time: Date) -> Self? {
        guard method == .ear, let birthday, (25...50).contains(celsius) else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        let months = calendar.dateComponents([.month], from: birthday.date, to: time).month ?? -1
        guard months >= 6 else { return nil }

        let tenths = Int((celsius * 10).rounded())
        let normalUpper = months < 36 ? 376 : 377
        let elevatedUpper = months < 36 ? 385 : 394
        guard tenths >= 354 else { return nil }
        if tenths <= normalUpper { return .normal }
        if tenths <= elevatedUpper { return .elevated }
        return .high
    }
}

enum DoseUnit: String, CaseIterable, Codable, Identifiable {
    case milliliters = "mL"
    case milligrams = "mg"

    var id: Self { self }
}

struct DoseAmount: Codable, Equatable {
    var value: Double
    var unit: DoseUnit
    var labelStrengthMGPerFiveML: Int?
}

struct FeverEntry: Codable, Identifiable, Equatable {
    enum Details: Codable, Equatable {
        case temperature(celsius: Double, method: TemperatureMethod)
        case dose(medicine: Medicine, amount: DoseAmount?)
    }

    var id = UUID()
    var time: Date
    var details: Details
}

struct Fever: Codable, Identifiable, Equatable {
    var id = UUID()
    var startedAt = Date()
    var endedAt: Date?
    // Retained for decoding the per-session stagger preference from older builds.
    var stagger = false
    var entries: [FeverEntry] = []

    var effectiveStart: Date {
        entries.reduce(startedAt) { earliest, entry in
            guard case .temperature = entry.details else { return earliest }
            return min(earliest, entry.time)
        }
    }

    func duration(at now: Date) -> TimeInterval {
        max(0, (endedAt ?? now).timeIntervalSince(effectiveStart))
    }

    func durationText(at now: Date, width: Duration.UnitsFormatStyle.UnitWidth = .abbreviated) -> String {
        let seconds = floor(duration(at: now) / 60) * 60
        guard seconds >= 60 else { return "Under a minute" }
        return Duration.seconds(seconds).formatted(
            .units(allowed: [.days, .hours, .minutes], width: width, maximumUnitCount: 3)
        )
    }
}

struct FeverSummary {
    struct Peak {
        var celsius: Double
        var time: Date
    }

    private(set) var peak: Peak?
    private(set) var readingCount = 0
    private(set) var doseCount = 0

    init(entries: [FeverEntry]) {
        for entry in entries {
            switch entry.details {
            case .temperature(let celsius, _):
                readingCount += 1
                if let peak, peak.celsius > celsius || (peak.celsius == celsius && peak.time <= entry.time) {
                    continue
                }
                peak = Peak(celsius: celsius, time: entry.time)
            case .dose:
                doseCount += 1
            }
        }
    }
}

struct Child: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var birthday: Birthday?
    var weight: Weight
    var fevers: [Fever] = []

    var activeFever: Fever? { fevers.first { $0.endedAt == nil } }

    func feverHistoryByYear(calendar: Calendar) -> [Date: [Fever]] {
        let past = fevers.filter { $0.endedAt != nil }
            .map { (fever: $0, start: $0.effectiveStart) }
            .sorted { $0.start > $1.start }
        return Dictionary(grouping: past) {
            calendar.dateInterval(of: .year, for: $0.start)?.start ?? .distantPast
        }.mapValues { $0.map(\.fever) }
    }

    // A new fever session does not reset a medication's interval or 24-hour limit.
    var doses: [TimedDose] { doses(excluding: nil) }

    func doses(excluding entryID: FeverEntry.ID?) -> [TimedDose] {
        fevers.flatMap(\.entries).compactMap { entry in
            guard entry.id != entryID, case let .dose(medicine, _) = entry.details else { return nil }
            return TimedDose(medicine: medicine, time: entry.time)
        }
    }
}

struct ReducerData: Codable, Equatable {
    var children: [Child] = []
    var familyZone: FamilyZone?
    var cloudLogs: [UUID: CloudLog] = [:]
    var temperatureUnit: TemperatureUnit =
        Locale.current.measurementSystem == .us ? .fahrenheit : .celsius
    var notifications = false
    var liveActivities = false
    var stagger = true
}

extension ReducerData {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        familyZone = try values.decodeIfPresent(FamilyZone.self, forKey: .familyZone)
        if familyZone != nil {
            cloudLogs = try values.decode([UUID: CloudLog].self, forKey: .cloudLogs)
        }
        children = try values.decode([Child].self, forKey: .children)
        temperatureUnit = try values.decode(TemperatureUnit.self, forKey: .temperatureUnit)
        notifications = try values.decode(Bool.self, forKey: .notifications)
        liveActivities = try values.decode(Bool.self, forKey: .liveActivities)
        if let saved = try values.decodeIfPresent(Bool.self, forKey: .stagger) {
            stagger = saved
        } else if children.contains(where: { $0.activeFever != nil }) {
            stagger = children.contains { $0.activeFever?.stagger == true }
        }
    }
}

struct TimedDose: Equatable {
    var medicine: Medicine
    var time: Date
}

struct MedicationWindow: Equatable {
    enum Limit: Equatable {
        case minimumInterval, stagger, dailyLimit

        var title: String {
            switch self {
            case .minimumInterval: "Minimum interval"
            case .stagger: "Three-hour stagger"
            case .dailyLimit: "24-hour dose limit"
            }
        }
    }

    var start: Date
    var end: Date
    var limit: Limit

    func remainingFraction(at now: Date) -> Double {
        min(1, max(0, end.timeIntervalSince(now) / end.timeIntervalSince(start)))
    }
}

struct MedicationClock: Identifiable {
    var medicine: Medicine
    var window: MedicationWindow?
    var lastDose: Date?
    var id: Medicine { medicine }

    func pendingWindow(at now: Date) -> MedicationWindow? {
        guard let window, window.end > now else { return nil }
        return window
    }
}

enum MedicationRules {
    static let staggerInterval: TimeInterval = 3 * 3600
    static let day: TimeInterval = 24 * 3600

    static func clocks(doses: [TimedDose], at now: Date, stagger: Bool) -> [MedicationClock] {
        let known = doses.filter { $0.time <= now }
        return Medicine.allCases.map { medicine in
            MedicationClock(
                medicine: medicine,
                window: window(for: medicine, doses: known, at: now, stagger: stagger),
                lastDose: known.filter { $0.medicine == medicine }.map(\.time).max()
            )
        }.sorted {
            ($0.pendingWindow(at: now)?.end ?? .distantFuture) < ($1.pendingWindow(at: now)?.end ?? .distantFuture)
        }
    }

    static func activeDose(in doses: [TimedDose], at now: Date) -> TimedDose? {
        doses
            .filter { $0.time <= now && now.timeIntervalSince($0.time) < $0.medicine.minimumInterval }
            .max { $0.time < $1.time }
    }

    /// The U.S. Drug Facts tables for the exact children's liquids linked in the app.
    /// Deliberately stops at the label bounds and never converts a dose to another product.
    static func labelAmount(for child: Child, at date: Date) -> Double? {
        let pounds = child.weight.pounds
        guard let birthday = child.birthday, (2...11).contains(birthday.age(at: date)),
              (24...95).contains(pounds) else { return nil }

        switch pounds {
        case ..<36: return 5
        case ..<48: return 7.5
        case ..<60: return 10
        case ..<72: return 12.5
        default: return 15
        }
    }

    static func window(
        for medicine: Medicine, doses: [TimedDose], at now: Date, stagger: Bool
    ) -> MedicationWindow? {
        let known = doses.filter { $0.time <= now }
        let same = known.filter { $0.medicine == medicine }.map(\.time).sorted(by: >)
        var windows: [MedicationWindow] = []

        if let last = same.first {
            windows.append(MedicationWindow(
                start: last, end: last.addingTimeInterval(medicine.minimumInterval), limit: .minimumInterval
            ))
        }

        if stagger, let lastOther = known.filter({ $0.medicine != medicine }).map(\.time).max() {
            windows.append(MedicationWindow(
                start: lastOther, end: lastOther.addingTimeInterval(staggerInterval), limit: .stagger
            ))
        }

        let recent = same.prefix { $0 > now.addingTimeInterval(-day) }
        if recent.count >= medicine.doseLimit {
            // Enough previous doses must age out, including any excess doses logged after the fact.
            let limitingDose = recent[medicine.doseLimit - 1]
            windows.append(MedicationWindow(
                start: limitingDose, end: limitingDose.addingTimeInterval(day), limit: .dailyLimit
            ))
        }

        return windows.max { $0.end < $1.end }
    }
}

extension ReducerData {
    func canJoin(_ zone: FamilyZone) -> Bool {
        familyZone == nil || familyZone == zone
    }

    // Only enabling a new owner zone includes existing local children.
    // Joining someone else's zone must never publish this phone's private logs.
    mutating func startFamily(_ zone: FamilyZone) {
        familyZone = zone
        for child in children { cloudLogs[child.id] = CloudLog(base: child, pendingCreation: true) }
    }

    mutating func trackNewChildren(since previous: ReducerData) -> Bool {
        guard let zone = familyZone, previous.familyZone == zone else { return false }
        let existing = Set(previous.children.map(\.id))
        var added = false
        for child in children where !existing.contains(child.id) && cloudLogs[child.id] == nil {
            cloudLogs[child.id] = CloudLog(base: child, pendingCreation: true)
            added = true
        }
        return added
    }

    var hasPendingChanges: Bool {
        children.contains { child in
            guard let log = cloudLogs[child.id] else { return false }
            return log.pendingCreation || child != log.base
        }
    }
}
