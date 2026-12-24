import Foundation
import Testing
@testable import Reducer

struct MedicationRulesTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func dose(_ medicine: Medicine, hoursAgo: Double = 0) -> TimedDose {
        TimedDose(medicine: medicine, time: now.addingTimeInterval(-hoursAgo * 3600))
    }

    @Test func sameMedicineIntervalsAndOptionalStagger() throws {
        let doses = [dose(.ibuprofen)]
        let motrin = try #require(MedicationRules.window(for: .ibuprofen, doses: doses, at: now, stagger: true))
        let tylenol = try #require(MedicationRules.window(for: .acetaminophen, doses: doses, at: now, stagger: true))
        #expect(motrin.end == now.addingTimeInterval(6 * 3600))
        #expect(tylenol.end == now.addingTimeInterval(3 * 3600))
        #expect(tylenol.limit == .stagger)
        #expect(MedicationRules.window(for: .acetaminophen, doses: doses, at: now, stagger: false) == nil)
    }

    @Test func crossTimerRespectsLaterSameMedicineInterval() throws {
        let doses = [dose(.ibuprofen, hoursAgo: 2), dose(.acetaminophen)]
        let motrin = try #require(MedicationRules.window(for: .ibuprofen, doses: doses, at: now, stagger: true))
        let tylenol = try #require(MedicationRules.window(for: .acetaminophen, doses: doses, at: now, stagger: true))
        #expect(motrin.end == now.addingTimeInterval(4 * 3600))
        #expect(motrin.limit == .minimumInterval)
        #expect(tylenol.end == now.addingTimeInterval(4 * 3600))
    }

    @Test func loggingTylenolExtendsMotrinFromThirtyMinutesToThreeHours() throws {
        let motrin = dose(.ibuprofen, hoursAgo: 5.5)
        let before = try #require(MedicationRules.window(
            for: .ibuprofen, doses: [motrin], at: now, stagger: true
        ))
        #expect(before.end.timeIntervalSince(now) == 30 * 60)

        let after = try #require(MedicationRules.window(
            for: .ibuprofen, doses: [motrin, dose(.acetaminophen)], at: now, stagger: true
        ))
        #expect(after.limit == .stagger)
        #expect(after.end.timeIntervalSince(now) == 3 * 3600)
    }

    @Test func activeColorSourceTracksRecentActualDoses() {
        let motrin = dose(.ibuprofen, hoursAgo: 0.5)
        let tylenol = dose(.acetaminophen)
        let future = dose(.ibuprofen, hoursAgo: -1)
        #expect(MedicationRules.activeDose(in: [motrin, future], at: now) == motrin)
        #expect(MedicationRules.activeDose(in: [motrin, tylenol], at: now) == tylenol)
        #expect(MedicationRules.activeDose(in: [motrin, tylenol], at: now.addingTimeInterval(4 * 3600)) == motrin)
        #expect(MedicationRules.activeDose(in: [motrin, tylenol], at: now.addingTimeInterval(6 * 3600)) == nil)
    }

    @Test func dashboardShowsEarlierStaggeredTimerAheadOfRecentlyGivenMedicine() throws {
        let doses = [dose(.ibuprofen, hoursAgo: 0.25)]
        let clocks = MedicationRules.clocks(doses: doses, at: now, stagger: true)
        let next = try #require(clocks.first?.pendingWindow(at: now))
        let later = try #require(clocks.last?.pendingWindow(at: now))
        #expect(clocks.map(\.medicine) == [.acetaminophen, .ibuprofen])
        #expect(next.limit == .stagger)
        #expect(next.end.timeIntervalSince(now) == 2.75 * 3600)
        #expect(later.limit == .minimumInterval)
        #expect(later.end.timeIntervalSince(now) == 5.75 * 3600)
        #expect(MedicationRules.activeDose(in: doses, at: now)?.medicine == .ibuprofen)

        let independent = MedicationRules.clocks(doses: doses, at: now, stagger: false)
        #expect(independent.map(\.medicine) == [.ibuprofen, .acetaminophen])
    }

    @Test func rollingLimitWaitsForEnoughDosesToAgeOut() throws {
        let doses = [0.0, 4, 8, 12, 16, 20].map { dose(.acetaminophen, hoursAgo: $0) }
        let window = try #require(MedicationRules.window(
            for: .acetaminophen, doses: doses, at: now, stagger: false
        ))
        #expect(window.end == now.addingTimeInterval(8 * 3600))
        #expect(window.limit == .dailyLimit)
        #expect(window.remainingFraction(at: window.end) == 0)
        let next = MedicationRules.window(for: .acetaminophen, doses: doses, at: window.end, stagger: false)
        #expect(next?.limit == .minimumInterval)
    }

    @Test func ibuprofenLimitCarriesAcrossSessionsAndIgnoresFutureEntries() throws {
        let events = [0.0, 5, 11, 17, -1].map {
            FeverEntry(time: dose(.ibuprofen, hoursAgo: $0).time, details: .dose(medicine: .ibuprofen, amount: nil))
        }
        let child = Child(name: "A", birthday: nil, weight: Weight(value: 35, unit: .pounds), fevers: [
            Fever(endedAt: now.addingTimeInterval(-3600), entries: Array(events[1...3])),
            Fever(entries: [events[0], events[4]])
        ])
        let window = try #require(MedicationRules.window(for: .ibuprofen, doses: child.doses, at: now, stagger: false))
        #expect(window.end == now.addingTimeInterval(7 * 3600))
        #expect(window.limit == .dailyLimit)
        let secondChild = Child(name: "B", birthday: nil, weight: Weight(value: 50, unit: .pounds))
        #expect(MedicationRules.window(for: .ibuprofen, doses: secondChild.doses, at: now, stagger: true) == nil)
    }

    @Test(arguments: [
        (23.99, nil), (24, 5), (35.9, 5), (36, 7.5), (48, 10), (60, 12.5), (72, 15), (95, 15), (95.01, nil)
    ] as [(Double, Double?)])
    func labelWeightBands(pounds: Double, expected: Double?) throws {
        let date = try #require(Calendar.current.date(byAdding: .year, value: -6, to: now))
        let child = Child(name: "A", birthday: Birthday(date), weight: Weight(value: pounds, unit: .pounds))
        #expect(MedicationRules.labelAmount(for: child, at: now) == expected)
    }

    @Test func labelAgeAndMetricWeight() throws {
        let calendar = Calendar(identifier: .gregorian)
        let six = try #require(calendar.date(byAdding: .year, value: -6, to: now))
        let twelve = try #require(calendar.date(byAdding: .year, value: -12, to: now))
        let one = try #require(calendar.date(byAdding: .year, value: -1, to: now))
        var child = Child(name: "A", birthday: Birthday(six), weight: Weight(value: 20, unit: .kilograms))
        #expect(MedicationRules.labelAmount(for: child, at: now) == 7.5)
        for birthday in [Birthday(one), Birthday(twelve), nil] {
            child.birthday = birthday
            #expect(MedicationRules.labelAmount(for: child, at: now) == nil)
        }
    }
}

struct EarTemperatureBandTests {
    @Test func ageBandsUseEarReadingsAndHandlePublishedBoundaries() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let calendar = Calendar(identifier: .gregorian)
        let toddler = Birthday(try #require(calendar.date(byAdding: .month, value: -24, to: now)))
        let older = Birthday(try #require(calendar.date(byAdding: .year, value: -6, to: now)))
        let infant = Birthday(try #require(calendar.date(byAdding: .month, value: -4, to: now)))

        func band(_ celsius: Double, birthday: Birthday?, method: TemperatureMethod = .ear) -> EarTemperatureBand? {
            EarTemperatureBand.classify(celsius: celsius, method: method, birthday: birthday, at: now)
        }

        #expect(band(37.6, birthday: toddler) == .normal)
        #expect(band(37.7, birthday: toddler) == .elevated)
        #expect(band(38.5, birthday: toddler) == .elevated)
        #expect(band(38.6, birthday: toddler) == .high)
        #expect(band(37.7, birthday: older) == .normal)
        #expect(band(TemperatureUnit.fahrenheit.celsius(from: 103.0), birthday: older) == .elevated)
        #expect(band(TemperatureUnit.fahrenheit.celsius(from: 103.1), birthday: older) == .high)
        #expect(band(35.3, birthday: older) == nil)
        #expect(band(38.6, birthday: older, method: .forehead) == nil)
        #expect(band(38.6, birthday: infant) == nil)
        #expect(band(38.6, birthday: nil) == nil)
    }
}

struct FeverSummaryTests {
    @Test func reportsPeakAndElapsedTimeFromSessionDates() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let peakTime = start.addingTimeInterval(3_600)
        let fever = Fever(startedAt: start, endedAt: start.addingTimeInterval(93_600), entries: [
            FeverEntry(time: start.addingTimeInterval(7_200), details: .temperature(celsius: 39, method: .forehead)),
            FeverEntry(time: peakTime, details: .temperature(celsius: 39, method: .oral)),
            FeverEntry(time: start, details: .temperature(celsius: 38, method: .oral)),
            FeverEntry(time: start, details: .dose(medicine: .ibuprofen, amount: nil))
        ])
        let summary = FeverSummary(entries: fever.entries)
        let peak = try #require(summary.peak)
        #expect(peak.celsius == 39)
        #expect(peak.time == peakTime)
        #expect(summary.readingCount == 3)
        #expect(summary.doseCount == 1)
        #expect(fever.duration(at: start.addingTimeInterval(180_000)) == 93_600)
        #expect(Fever(startedAt: start).duration(at: start.addingTimeInterval(120)) == 120)
        #expect(FeverSummary(entries: []).peak == nil)
    }

    @Test func backdatedTemperatureExtendsDurationUntilCorrected() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let now = start.addingTimeInterval(600)
        var fever = Fever(startedAt: start, entries: [
            FeverEntry(time: start.addingTimeInterval(-7_200), details: .dose(medicine: .ibuprofen, amount: nil))
        ])
        #expect(fever.duration(at: now) == 600)

        let reading = FeverEntry(time: start.addingTimeInterval(-3_600),
                                 details: .temperature(celsius: 38.2, method: .ear))
        fever.entries.append(reading)
        #expect(fever.effectiveStart == reading.time)
        #expect(fever.duration(at: now) == 4_200)
        fever.endedAt = now
        #expect(fever.duration(at: now.addingTimeInterval(86_400)) == 4_200)

        fever.entries.removeAll { $0.id == reading.id }
        #expect(fever.effectiveStart == start)
        #expect(fever.duration(at: now) == 600)
    }
}

struct StaggerSettingsTests {
    @Test func staggerDefaultsOn() {
        #expect(ReducerData().stagger)
    }

    @Test(arguments: [true, false])
    func migratesActiveLegacyPreferenceAndPersistsTheGlobalChoice(enabled: Bool) throws {
        let child = Child(name: "A", birthday: nil, weight: Weight(value: 35, unit: .pounds),
                          fevers: [Fever(stagger: enabled)])
        let data = ReducerData(children: [child])
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        var legacy = try #require(JSONSerialization.jsonObject(with: encoder.encode(data)) as? [String: Any])
        legacy.removeValue(forKey: "stagger")

        let migrated = try decoder.decode(ReducerData.self, from: JSONSerialization.data(withJSONObject: legacy))
        #expect(migrated.stagger == enabled)
        var disabled = migrated
        disabled.stagger = false
        let restored = try decoder.decode(ReducerData.self, from: encoder.encode(disabled))
        #expect(!restored.stagger)
        #expect(restored.children == [child])
    }
}

@MainActor
struct FeverStoreTests {
    @Test func endAndResumeKeepTheSameLog() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "log.json")
        let store = FeverStore(file: file)
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let dose = FeverEntry(time: start.addingTimeInterval(600), details: .dose(medicine: .ibuprofen, amount: nil))
        let reading = FeverEntry(time: start.addingTimeInterval(300), details: .temperature(celsius: 39, method: .oral))
        let fever = Fever(startedAt: start, entries: [dose, reading])
        let older = Fever(startedAt: start.addingTimeInterval(-3600), endedAt: start)
        let child = Child(name: "A", weight: Weight(value: 35, unit: .pounds), fevers: [older, fever])
        #expect(store.save { $0.children = [child] })
        #expect(!store.resumeFever(older.id, of: child.id))
        #expect(!store.endFever(older.id, of: child.id))
        #expect(store.endFever(fever.id, of: child.id))
        #expect(store.child(child.id)?.fevers.last?.endedAt == dose.time)
        #expect(store.resumeFever(fever.id, of: child.id))
        let reopened = FeverStore(file: file)
        #expect(reopened.child(child.id) == child)
        let latest = FeverEntry(time: start.addingTimeInterval(900), details: reading.details)
        #expect(reopened.saveEntry(latest, in: fever.id, of: child.id))
        #expect(reopened.endFever(fever.id, of: child.id))
        #expect(reopened.child(child.id)?.fevers.last?.endedAt == latest.time)
    }

    @Test func endingEmptyOrEntirelyBackdatedLogKeepsTimesInOrder() {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FeverStore(file: root.appending(path: "log.json"))
        let fever = Fever()
        let child = Child(name: "A", weight: Weight(value: 35, unit: .pounds), fevers: [fever])
        #expect(store.save { $0.children = [child] })
        #expect(store.endFever(fever.id, of: child.id))
        #expect(store.child(child.id)?.fevers.first?.endedAt == fever.startedAt)
        #expect(store.resumeFever(fever.id, of: child.id))
        let earlier = fever.startedAt.addingTimeInterval(-3600)
        let reading = FeverEntry(time: earlier, details: .temperature(celsius: 38, method: .ear))
        #expect(store.saveEntry(reading, in: fever.id, of: child.id))
        #expect(store.endFever(fever.id, of: child.id))
        #expect(store.child(child.id)?.fevers.first?.startedAt == earlier)
        #expect(store.child(child.id)?.fevers.first?.endedAt == earlier)
    }

    @Test func persistsConcurrentFeversAndPreservesAnUnreadableFile() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "log.json")
        let store = FeverStore(file: file)
        let first = Child(name: "A", birthday: nil, weight: Weight(value: 35, unit: .pounds), fevers: [Fever()])
        let second = Child(name: "B", birthday: nil, weight: Weight(value: 45, unit: .pounds), fevers: [Fever()])
        #expect(store.save { $0.children = [first, second] })
        let fever = try #require(first.activeFever)
        let dose = FeverEntry(time: .now, details: .dose(
            medicine: .ibuprofen, amount: DoseAmount(value: 5, unit: .milliliters, labelStrengthMGPerFiveML: 100)
        ))
        #expect(store.saveEntry(dose, in: fever.id, of: first.id))

        let restored = FeverStore(file: file)
        #expect(restored.child(first.id)?.activeFever?.entries == [dose])
        #expect(restored.child(second.id)?.activeFever?.entries == [])
        let damaged = Data("invalid JSON".utf8)
        try damaged.write(to: file, options: .atomic)
        restored.reload()
        #expect(restored.loadFailed)
        #expect(!restored.save { $0.children = [] })
        #expect(try Data(contentsOf: file) == damaged)
    }

    @Test func deletingOneFeverPreservesBothChildHistoriesAndRecalculatesDoseHistory() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "log.json")
        let store = FeverStore(file: file)
        let now = Date.now
        let older = (1...120).map { offset in
            let start = now.addingTimeInterval(-Double(offset) * 14 * 86_400)
            return Fever(startedAt: start, endedAt: start.addingTimeInterval(86_400))
        }
        let entry = FeverEntry(time: now.addingTimeInterval(-3_600), details: .dose(medicine: .ibuprofen, amount: nil))
        let practice = Fever(startedAt: entry.time, endedAt: now, entries: [entry])
        let active = Fever(startedAt: now)
        let a = Child(name: "A", birthday: nil, weight: Weight(value: 35, unit: .pounds),
                      fevers: older + [practice, active])
        let b = Child(name: "B", birthday: nil, weight: Weight(value: 40, unit: .pounds), fevers: [Fever()])
        #expect(store.save { $0.children = [a, b] })
        let restored = FeverStore(file: file)
        let before = try #require(restored.child(a.id))
        #expect(MedicationRules.window(for: .ibuprofen, doses: before.doses, at: now, stagger: false) != nil)

        #expect(restored.deleteFever(practice.id, of: a.id))
        let reopened = FeverStore(file: file)
        let after = try #require(reopened.child(a.id))
        #expect(after.fevers == older + [active])
        #expect(after.activeFever?.id == active.id)
        #expect(after.doses.isEmpty)
        #expect(reopened.child(b.id) == b)

        #expect(reopened.restoreFever(practice, of: a.id))
        #expect(reopened.restoreFever(practice, of: a.id))
        let undone = try #require(FeverStore(file: file).child(a.id))
        #expect(undone.fevers.filter { $0.id == practice.id } == [practice])
        #expect(undone.doses == [TimedDose(medicine: .ibuprofen, time: entry.time)])

        #expect(reopened.deleteFever(active.id, of: a.id))
        #expect(reopened.child(a.id)?.activeFever == nil)
        #expect(reopened.restoreFever(active, of: a.id))
        #expect(reopened.child(a.id)?.activeFever == active)
    }

    @Test func editingFeverTimesPreservesRecordedEntries() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FeverStore(file: root.appending(path: "log.json"))
        let now = Date.now
        let originalStart = now.addingTimeInterval(-4_000)
        let entry = FeverEntry(time: now.addingTimeInterval(-100), details: .temperature(celsius: 37, method: .oral))
        let fever = Fever(startedAt: originalStart, endedAt: now, entries: [entry])
        let child = Child(name: "A", birthday: nil, weight: Weight(value: 35, unit: .pounds), fevers: [fever])
        #expect(store.save { $0.children = [child] })
        #expect(!store.updateFeverTimes(fever.id, of: child.id, startedAt: now, endedAt: originalStart))
        #expect(!store.updateFeverTimes(fever.id, of: child.id, startedAt: originalStart, endedAt: nil))
        let revisedEnd = now.addingTimeInterval(-500)
        #expect(store.updateFeverTimes(fever.id, of: child.id, startedAt: originalStart, endedAt: revisedEnd))
        let edited = try #require(store.child(child.id)?.fevers.first)
        #expect(edited.endedAt == revisedEnd)
        #expect(edited.entries == [entry])
    }
}

struct FeverHistoryTests {
    @Test func completedSessionsUseEffectiveStartAndSortNewestFirst() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let jan1 = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        let dec31 = jan1.addingTimeInterval(-3600)
        let reading = FeverEntry(time: dec31, details: .temperature(celsius: 38, method: .ear))
        let spanning = Fever(startedAt: jan1, endedAt: jan1.addingTimeInterval(600), entries: [reading])
        let older = Fever(startedAt: dec31.addingTimeInterval(-86400), endedAt: dec31)
        let recent = Fever(startedAt: jan1.addingTimeInterval(86400), endedAt: jan1.addingTimeInterval(90000))
        let child = Child(name: "A", weight: Weight(value: 35, unit: .pounds),
                          fevers: [older, recent, Fever(), spanning])
        let history = child.feverHistoryByYear(calendar: calendar)
        let previousYear = try #require(calendar.dateInterval(of: .year, for: dec31)?.start)
        #expect(history == [jan1: [recent], previousYear: [spanning, older]])
    }
}

struct LiveActivityTests {
    @Test func staysVisibleUntilLastTimerEnds() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let first = FeverActivityAttributes.Timer(
            medicineName: "Tylenol", isMotrin: false, start: start, end: start.addingTimeInterval(60)
        )
        let last = FeverActivityAttributes.Timer(
            medicineName: "Motrin", isMotrin: true, start: start, end: start.addingTimeInterval(120)
        )
        let state = FeverActivityAttributes.ContentState(timers: [last, first], activeMedicineName: first.medicineName)
        #expect(state.deadline == last.end)
        #expect(state.runningTimers(at: first.end, isStale: false) == [last])
        #expect(state.runningTimers(at: last.end, isStale: false).isEmpty)
        #expect(state.runningTimers(at: start, isStale: true).isEmpty)
    }
}
