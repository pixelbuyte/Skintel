import Foundation
import Testing
@testable import SkintelCore

// Face Scan Pro unlocks, bands, trends, breakout pattern, spot counts, redness baseline and barrier
// (PRO-SPEC §5).

private typealias Zones = [FaceZone: [FaceMetric: Int]]

private func entry(_ day: String, _ stage: FaceScanStage = .daily, ok: Bool = true, cycle: String = "",
                   _ zones: Zones = [:]) -> FaceScanEntry {
    let results = zones.map { FaceZoneResult(zone: $0.key, scores: $0.value) }
    return FaceScanEntry(day: day, stage: stage, result: FaceScanResult(quality: FaceQuality(ok: ok), zones: results),
                         cycleId: cycle)
}

/// A `.report` entry whose summary identifies it.
private func reportEntry(_ day: String, summary: String, ok: Bool = true, cycle: String = "") -> FaceScanEntry {
    let result = FaceScanResult(quality: FaceQuality(ok: ok), summary: summary,
                                report: FaceReport(oilPattern: .combination, redness: .steady, barrier: .steady, marks: .fading))
    return FaceScanEntry(day: day, stage: .report, result: result, cycleId: cycle)
}

private typealias Counts = [FaceZone: [FaceSpotKind: Int]]

/// Like `entry`, with counts per zone (each zone also gets a redness score, so it is a real read).
private func counted(_ day: String, _ stage: FaceScanStage = .daily, cycle: String = "", _ counts: Counts) -> FaceScanEntry {
    let results = counts.map { FaceZoneResult(zone: $0.key, scores: [.redness: 10], counts: $0.value) }
    return FaceScanEntry(day: day, stage: stage, result: FaceScanResult(quality: FaceQuality(ok: true), zones: results),
                         cycleId: cycle)
}

/// `n` consecutive counted scans from 2026-10-01: day 1 is the baseline sweep, the rest daily photos.
private func countedRun(_ n: Int, cycle: String = "", _ counts: (Int) -> Counts) -> [FaceScanEntry] {
    (0..<n).map { counted(String(format: "2026-10-%02d", $0 + 1), $0 == 0 ? .baseline : .daily, cycle: cycle, counts($0)) }
}

/// Breakouts on the chin and clogged pores on the nose; every other zone counted and clear.
private func spots(chin: Int, nose: Int = 0, forehead: Int = 0, cheeks: Int = 0) -> Counts {
    [.chin: [.raisedBlemish: chin], .nose: [.cloggedPore: nose], .forehead: [.raisedBlemish: forehead],
     .leftCheek: [.raisedBlemish: cheeks], .rightCheek: [.raisedBlemish: cheeks]]
}

/// The same redness on nose and both cheeks.
private func redness(_ value: Int) -> Zones {
    [.nose: [.redness: value], .leftCheek: [.redness: value], .rightCheek: [.redness: value]]
}

/// `n` consecutive scans from 2026-10-01: day 1 is the baseline sweep, the rest are daily photos.
private func run(_ n: Int, cycle: String = "", _ zones: (Int) -> Zones = { _ in [:] }) -> [FaceScanEntry] {
    (0..<n).map { entry(String(format: "2026-10-%02d", $0 + 1), $0 == 0 ? .baseline : .daily, cycle: cycle, zones($0)) }
}

private func nearly(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

// MARK: - Unlocks

@Test func unlocksFollowScanCountNotCalendarDays() {
    let none = FaceCalibration(entries: [])
    #expect(none.scanCount == 0)
    #expect(none.unlocked.isEmpty)
    #expect(none.nextMilestone == .faceMap)
    #expect(none.progress(for: .faceMap) == 0)

    // Two scans ten days apart still count as two: a gap never extrapolates a day.
    let gappy = FaceCalibration(entries: [entry("2026-10-01", .baseline), entry("2026-10-11")])
    #expect(gappy.scanCount == 2)
    #expect(gappy.isUnlocked(.faceMap))
    #expect(!gappy.isUnlocked(.breakoutPattern))
    #expect(gappy.scansToGo(for: .breakoutPattern) == 1)

    #expect(FaceCalibration(entries: run(1)).unlocked == [.faceMap])
    #expect(FaceCalibration(entries: run(3)).unlocked == [.faceMap, .breakoutPattern])
    #expect(FaceCalibration(entries: run(4)).unlocked == [.faceMap, .breakoutPattern])
    #expect(FaceCalibration(entries: run(5)).unlocked == [.faceMap, .breakoutPattern, .rednessBaseline])
    #expect(FaceCalibration.Milestone.allCases.map(\.label) == ["Face map", "Breakout pattern", "Redness baseline", "Full report"])
    #expect(FaceCalibration(entries: run(5)).nextMilestone == .fullReport)
}

@Test func faceMapNeedsABaselineSweepNotJustAScan() {
    // Seven daily photos open Days 3 and 5 but not the map: it is built from the Day 1 sweep.
    let dailiesOnly = FaceCalibration(entries: (1...7).map { entry(String(format: "2026-10-%02d", $0)) })
    #expect(dailiesOnly.scanCount == 7)
    #expect(!dailiesOnly.hasBaselineScan)
    #expect(!dailiesOnly.isUnlocked(.faceMap))
    #expect(dailiesOnly.progress(for: .faceMap) == 1)               // the ring is full, the map is not open
    #expect(dailiesOnly.unlocked == [.breakoutPattern, .rednessBaseline])
    #expect(dailiesOnly.nextMilestone == .faceMap)

    #expect(FaceCalibration(entries: [entry("2026-10-01")]).unlocked.isEmpty)
    #expect(FaceCalibration(entries: [entry("2026-10-01", .baseline)]).isUnlocked(.faceMap))
    // A baseline that failed quality is not a baseline.
    #expect(!FaceCalibration(entries: [entry("2026-10-01", .baseline, ok: false), entry("2026-10-02")]).isUnlocked(.faceMap))
    // A final sweep is not a baseline.
    #expect(!FaceCalibration(entries: [entry("2026-10-01", .final)]).isUnlocked(.faceMap))
    #expect(FaceCalibration.Milestone.allCases.filter(\.requiresBaselineScan) == [.faceMap])
}

@Test func fullReportNeedsAFinalSweepAsWellAsSevenScans() {
    var week = run(7)
    let withoutFinal = FaceCalibration(entries: week)
    #expect(withoutFinal.scanCount == 7)
    #expect(withoutFinal.progress(for: .fullReport) == 1)        // the ring fills …
    #expect(!withoutFinal.isUnlocked(.fullReport))               // … but the report stays closed
    #expect(withoutFinal.nextMilestone == .fullReport)
    #expect(withoutFinal.scansToGo(for: .fullReport) == 0)

    week[6].stage = .final
    let withFinal = FaceCalibration(entries: week)
    #expect(withFinal.hasFinalScan)
    #expect(withFinal.isUnlocked(.fullReport))
    #expect(withFinal.unlocked == FaceCalibration.Milestone.allCases)
    #expect(withFinal.nextMilestone == nil)

    // A final sweep on day 6 of 7 does not open it early.
    var short = run(6)
    short[5].stage = .final
    #expect(!FaceCalibration(entries: short).isUnlocked(.fullReport))
}

@Test func progressIsCountOverNeededCappedAtOne() {
    let two = FaceCalibration(entries: run(2))
    #expect(nearly(two.progress(for: .breakoutPattern), 2.0 / 3.0))
    #expect(nearly(two.progress(for: .rednessBaseline), 0.4))
    #expect(nearly(two.progress(for: .fullReport), 2.0 / 7.0))
    #expect(two.progress(for: .faceMap) == 1)
    #expect(FaceCalibration(entries: run(9)).progress(for: .fullReport) == 1)
    #expect(FaceCalibration.Milestone.allCases.map(\.scansNeeded) == [1, 3, 5, 7])
}

// MARK: - Which scans count

@Test func oneScanPerDayAndADailyNeverDisplacesASweep() {
    // Two daily photos on one day: the later one counts.
    let dailies = FaceCalibration(entries: [entry("2026-10-02", .daily, [.nose: [.pores: 10]]),
                                            entry("2026-10-02", .daily, [.nose: [.pores: 90]])])
    #expect(dailies.scanCount == 1)
    #expect(dailies.latestScore(zone: .nose, metric: .pores) == 90)

    // A daily photo after the baseline sweep the same day does not replace it, stage or scores.
    let a = entry("2026-10-01", .baseline, [.nose: [.pores: 10]])
    let b = entry("2026-10-01", .daily, [.nose: [.pores: 90]])
    let c = entry("2026-10-02", .daily, [.nose: [.pores: 50]])
    let cal = FaceCalibration(entries: [a, b, c])
    #expect(cal.scanCount == 2)
    #expect(cal.days == ["2026-10-01", "2026-10-02"])
    #expect(cal.scores(zone: .nose, metric: .pores) == [10, 50])
    #expect(cal.hasBaselineScan)
    #expect(cal.isUnlocked(.faceMap))

    // Order does not matter for that: a daily first, the sweep after, the sweep still counts.
    let reversed = FaceCalibration(entries: [b, a])
    #expect(reversed.scans.map(\.stage) == [.baseline])
    #expect(reversed.latestScore(zone: .nose, metric: .pores) == 10)

    // Same for the final sweep: a daily photo after it the same day cannot unlock-erase it.
    var week = run(7)
    week[6] = entry("2026-10-07", .final)
    week.append(entry("2026-10-07", .daily))
    let withLateDaily = FaceCalibration(entries: week)
    #expect(withLateDaily.scanCount == 7)
    #expect(withLateDaily.hasFinalScan)
    #expect(withLateDaily.isUnlocked(.fullReport))

    // Two sweeps on one day: the later one counts.
    let sweeps = FaceCalibration(entries: [entry("2026-10-01", .baseline), entry("2026-10-01", .final)])
    #expect(sweeps.scans.map(\.stage) == [.final])

    // Three entries for one day are still one scan, and a timestamp's day part is the day.
    #expect(FaceCalibration(entries: [entry("2026-10-01"), entry("2026-10-01T08:00:00Z"), entry("2026-10-01")]).scanCount == 1)
}

@Test func qualityIsCheckedBeforeThePerDayPick() {
    // A good scan followed by a failed retake the same day still counts: the failure is dropped
    // first, so it cannot erase the good read.
    let goodThenBad = FaceCalibration(entries: [entry("2026-10-04", .daily, [.chin: [.redness: 33]]), entry("2026-10-04", ok: false)])
    #expect(goodThenBad.scanCount == 1)
    #expect(goodThenBad.latestScore(zone: .chin, metric: .redness) == 33)
    #expect(FaceCalibration(entries: [entry("2026-10-04", ok: false), entry("2026-10-04")]).scanCount == 1)
    #expect(FaceCalibration(entries: [entry("2026-10-04", ok: false), entry("2026-10-04", ok: false)]).scanCount == 0)

    // A failed sweep does not hide a good daily photo from the same day, and is not a sweep.
    let failedSweep = FaceCalibration(entries: [entry("2026-10-01", .baseline, ok: false), entry("2026-10-01")])
    #expect(failedSweep.scanCount == 1)
    #expect(failedSweep.scans.map(\.stage) == [.daily])
    #expect(!failedSweep.hasBaselineScan)

    let cal = FaceCalibration(entries: [entry("2026-10-01"), entry("2026-10-02", ok: false), entry("2026-10-03")])
    #expect(cal.days == ["2026-10-01", "2026-10-03"])

    // A failed final sweep does not unlock the report.
    var week = run(7)
    week[6] = entry("2026-10-07", .final, ok: false)
    #expect(!FaceCalibration(entries: week).isUnlocked(.fullReport))
    // A stored entry that could not be read at all never counts.
    #expect(FaceCalibration(entries: [FaceScanEntry(day: "2026-10-01", stage: .baseline, result: .unreadable)]).scanCount == 0)
}

@Test func reportEntriesAreNotScansAndFeedLatestReport() {
    var week = run(7)
    week[6].stage = .final
    let report = reportEntry("2026-10-07", summary: "Week done.")

    // A final sweep followed by its report the same day: the sweep still counts, the report does not.
    let cal = FaceCalibration(entries: week + [report])
    #expect(cal.scanCount == 7)
    #expect(cal.hasFinalScan)
    #expect(cal.isUnlocked(.fullReport))
    #expect(cal.scans.map(\.stage).filter { $0 == .report }.isEmpty)
    #expect(cal.latestReport?.summary == "Week done.")
    #expect(cal.latestReport?.report?.barrier == .steady)

    // A report on its own is not a scan: nothing counts, nothing unlocks, today is not "scanned".
    let alone = FaceCalibration(entries: [reportEntry("2026-10-07", summary: "x")])
    #expect(alone.scanCount == 0 && alone.unlocked.isEmpty)
    #expect(alone.latestReport != nil)
    #expect(!alone.scannedToday(now: Date(timeIntervalSince1970: 1_791_000_000)))

    // No report entry, no latest report.
    #expect(FaceCalibration(entries: week).latestReport == nil)
}

@Test func latestReportIsTheNewestUsableOne() {
    // Newest by day, whatever the array order.
    let byDay = FaceCalibration(entries: [reportEntry("2026-10-09", summary: "late"), reportEntry("2026-10-07", summary: "early")])
    #expect(byDay.latestReport?.summary == "late")
    // Same day: the later entry wins.
    let sameDay = FaceCalibration(entries: [reportEntry("2026-10-07", summary: "first"), reportEntry("2026-10-07", summary: "second")])
    #expect(sameDay.latestReport?.summary == "second")
    // A report that failed quality is skipped for an older good one.
    let failed = FaceCalibration(entries: [reportEntry("2026-10-07", summary: "good"), reportEntry("2026-10-08", summary: "bad", ok: false)])
    #expect(failed.latestReport?.summary == "good")
    // A malformed day is ignored.
    #expect(FaceCalibration(entries: [reportEntry("garbage", summary: "x")]).latestReport == nil)
}

@Test func onlyTheGivenCyclesEntriesCount() {
    let cycleA = countedRun(3, cycle: "a") { _ in spots(chin: 4) }
    let cycleB = countedRun(2, cycle: "b") { _ in spots(chin: 4) } + [reportEntry("2026-10-08", summary: "B report", cycle: "b")]
    let legacy = [entry("2026-10-20", .baseline)]                        // stored before cycles: cycleId ""
    let all = cycleA + cycleB + legacy

    let a = FaceCalibration(entries: all, cycleId: "a")
    #expect(a.cycleId == "a")
    #expect(a.scanCount == 3)
    #expect(a.breakoutPattern?.area == .chin)
    #expect(a.latestReport == nil)

    let b = FaceCalibration(entries: all, cycleId: "b")
    #expect(b.scanCount == 2)
    #expect(b.breakoutPattern == nil)
    #expect(b.latestReport?.summary == "B report")

    // The default cycle is the one entries get when stored without an id.
    let none = FaceCalibration(entries: all)
    #expect(none.cycleId == "" && none.days == ["2026-10-20"])
    #expect(FaceCalibration(entries: all, cycleId: "c").scanCount == 0)

    // The same day in two cycles is two scans, one per cycle: cycles never dedupe against each other.
    #expect(FaceCalibration(entries: [entry("2026-10-01", cycle: "a"), entry("2026-10-01", cycle: "b")], cycleId: "a").scanCount == 1)
}

@Test func malformedDaysAreIgnoredAndOrderIsByDay() {
    let cal = FaceCalibration(entries: [
        entry("2026-10-03"), entry("garbage"), entry("2026-02-30"), entry(""), entry("2026-10-01"), entry("2026-9-2"),
    ])
    #expect(cal.days == ["2026-10-01", "2026-10-03"])
    #expect(FaceCalibration(entries: [entry("2026-10-01T23:59:00-07:00")]).days == ["2026-10-01"])
}

@Test func scannedTodayUsesTheInjectedClockAndTimeZone() throws {
    // 2026-09-25 03:30 UTC is still the 24th in Los Angeles.
    let now = Date(timeIntervalSince1970: 1_790_307_000)
    let utc = try #require(TimeZone(identifier: "UTC"))
    let la = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let cal = FaceCalibration(entries: [entry("2026-09-24")])
    #expect(cal.scannedToday(now: now, timeZone: la))
    #expect(!cal.scannedToday(now: now, timeZone: utc))
    // Today's scan failing quality leaves the prompt up.
    #expect(!FaceCalibration(entries: [entry("2026-09-24", ok: false)]).scannedToday(now: now, timeZone: la))
    #expect(!FaceCalibration(entries: []).scannedToday(now: now, timeZone: la))
}

// MARK: - Bands

@Test func bandsSplitAt25And60() {
    #expect(FaceCalibration.band(0) == .clear)
    #expect(FaceCalibration.band(24) == .clear)
    #expect(FaceCalibration.band(25) == .mild)
    #expect(FaceCalibration.band(59) == .mild)
    #expect(FaceCalibration.band(60) == .noticeable)
    #expect(FaceCalibration.band(100) == .noticeable)
    // Out-of-range input still lands in a band.
    #expect(FaceCalibration.band(-5) == .clear)
    #expect(FaceCalibration.band(140) == .noticeable)
    #expect(FaceCalibration.Band.allCases.map(\.rawValue) == ["clear", "mild", "noticeable"])
    #expect(FaceCalibration.Band.allCases.map(\.label) == ["None", "Some", "Noticeable"])
}

// MARK: - Trends

private func chin(_ values: [Int], metric: FaceMetric = .redness) -> [FaceScanEntry] {
    values.enumerated().map { entry(String(format: "2026-10-%02d", $0.offset + 1), .daily, [.chin: [metric: $0.element]]) }
}

@Test func trendComparesLatestWithFirstAtTenPoints() {
    func trend(_ values: [Int]) -> FaceCalibration.Trend? {
        FaceCalibration(entries: chin(values)).trend(zone: .chin, metric: .redness)
    }
    #expect(trend([50, 40]) == .calmer)                 // exactly -10
    #expect(trend([50, 41]) == .same)                   // -9
    #expect(trend([50, 60]) == .more)                   // exactly +10
    #expect(trend([50, 59]) == .same)                   // +9
    #expect(trend([50, 50]) == .same)
    #expect(trend([80, 99, 20, 70]) == .calmer)         // only first and latest matter: 80 → 70
    #expect(trend([30, 99, 0, 45]) == .more)            // 30 → 45
    #expect(trend([]) == nil)
    #expect(trend([50]) == nil)
    #expect(FaceCalibration.Trend.allCases.map(\.label) == ["Calmer", "About the same", "More"])
}

@Test func trendSkipsScansWithoutThatZoneAndPoorQualityDays() {
    let entries = [
        entry("2026-10-01", .baseline, [.chin: [.redness: 70]]),
        entry("2026-10-02", .daily, [.nose: [.redness: 10]]),                     // no chin: skipped
        entry("2026-10-03", .daily, [.chin: [.redness: 0]]),
        entry("2026-10-04", .daily, ok: false, [.chin: [.redness: 99]]),            // poor quality: ignored
        entry("2026-10-05", .daily, [.chin: [.redness: 40]]),
    ]
    let cal = FaceCalibration(entries: entries)
    #expect(cal.scores(zone: .chin, metric: .redness) == [70, 0, 40])
    #expect(cal.trend(zone: .chin, metric: .redness) == .calmer)    // 70 → 40
    #expect(cal.trend(zone: .nose, metric: .redness) == nil)        // one score only
    #expect(cal.trend(zone: .chin, metric: .pores) == nil)

    // Order comes from the day, not from where the entry sits in the array.
    let shuffled = FaceCalibration(entries: Array(chin([20, 90]).reversed()))
    #expect(shuffled.trend(zone: .chin, metric: .redness) == .more)
    #expect(shuffled.latestScore(zone: .chin, metric: .redness) == 90)
}

// MARK: - Breakout pattern (Day 3)

@Test func breakoutPatternNeedsThreeCountedScans() {
    #expect(FaceCalibration(entries: countedRun(2) { _ in spots(chin: 4) }).breakoutPattern == nil)
    #expect(FaceCalibration(entries: countedRun(3) { _ in spots(chin: 4) }).breakoutPattern?.area == .chin)
    // Three days, one of them unreadable: only two scans, so still nothing.
    var entries = countedRun(3) { _ in spots(chin: 4) }
    entries[1].result.quality.ok = false
    #expect(FaceCalibration(entries: entries).breakoutPattern == nil)
    // Three scans, but one is an older read without counts: only two can say where they sit.
    let mixed = countedRun(2) { _ in spots(chin: 4) } + [entry("2026-10-03", .daily, [.chin: [.raisedBlemishes: 70]])]
    let cal = FaceCalibration(entries: mixed)
    #expect(cal.isUnlocked(.breakoutPattern))
    #expect(cal.breakoutPattern == nil)
}

@Test func breakoutPatternNamesTheAreaHoldingHalf() {
    func area(_ counts: Counts) -> FaceCalibration.BreakoutPattern.Area? {
        FaceCalibration(entries: countedRun(3) { _ in counts }).breakoutPattern?.area
    }
    #expect(area(spots(chin: 3)) == .chin)
    #expect(area(spots(chin: 2, nose: 2)) == .chin)                    // exactly half is enough, chin first
    #expect(area(spots(chin: 1, nose: 2, forehead: 1)) == .tZone)      // 3 of 4 on forehead and nose
    #expect(area(spots(chin: 1, cheeks: 1)) == .cheeks)                // 2 of 3 on the two cheeks
    #expect(area(spots(chin: 2, nose: 2, forehead: 1, cheeks: 1)) == .spread)   // chin 2/7, T-zone 3/7, cheeks 2/7
    #expect(area(spots(chin: 1)) == .few)                               // one a scan is under two
    #expect(area(spots(chin: 0)) == .few)
    #expect(FaceCalibration.BreakoutPattern.Area.allCases.map(\.label)
            == ["Few breakouts", "T-zone", "Cheeks", "Chin and jaw", "All over"])
}

@Test func breakoutPatternAddsUpAcrossScansAndLeavesMarksOut() {
    // Two on the chin every day (6) outweighs one bad forehead morning (5): 6 of 11 is the chin.
    let days: [Counts] = [spots(chin: 2), spots(chin: 2, forehead: 5), spots(chin: 2)]
    let pattern = FaceCalibration(entries: countedRun(3) { days[$0] }).breakoutPattern
    #expect(pattern?.area == .chin)
    #expect(pattern?.zones == [.chin, .forehead])
    #expect(nearly(pattern?.perScan ?? -1, 11.0 / 3.0))

    // Red and brown marks are what breakouts leave behind: counted, but not part of the pattern.
    let marks: Counts = [.chin: [.raisedBlemish: 3], .leftCheek: [.redMark: 9, .brownMark: 9], .rightCheek: [.redMark: 9]]
    #expect(FaceCalibration(entries: countedRun(3) { _ in marks }).breakoutPattern?.area == .chin)

    // Zones with none are not listed; ties keep zone order.
    let tie = FaceCalibration.classifyBreakouts(perZone: [.chin: 2, .forehead: 2, .nose: 0], scans: 1)
    #expect(tie.zones == [.forehead, .chin])
    #expect(tie.area == .chin)
    #expect(FaceCalibration.classifyBreakouts(perZone: [:], scans: 0) == .init(area: .few, zones: [], perScan: 0))
}

// MARK: - Spot counts across the week

@Test func spotSeriesAndTrendReadCountedScansOnly() {
    let entries = countedRun(2) { [spots(chin: 4, nose: 2), spots(chin: 3, nose: 1)][$0] }
        + [entry("2026-10-03", .daily, [.chin: [.redness: 40]])]                 // an older read: no counts
        + [counted("2026-10-04", .daily, [.chin: [.raisedBlemish: 1, .redMark: 2], .nose: [.cloggedPore: 1]])]
    let cal = FaceCalibration(entries: entries)
    #expect(cal.spotSeries(FaceSpotKind.blemishes) == [
        .init(day: "2026-10-01", count: 6), .init(day: "2026-10-02", count: 4), .init(day: "2026-10-04", count: 2),
    ])
    #expect(cal.spotSeries().map(\.count) == [6, 4, 4])                     // every kind: the red marks count too
    #expect(cal.spotTrend() == .fewer)                                       // breakouts and pores: 6 → 2
    #expect(cal.spotTrend([.redMark]) == .more)                              // 0 → 2
    #expect(FaceCalibration(entries: countedRun(1) { _ in spots(chin: 4) }).spotTrend() == nil)
    #expect(FaceCalibration(entries: run(5)).spotTrend() == nil)
}

@Test func spotTrendNeedsTwoAndAQuarter() {
    #expect(FaceCalibration.classifySpots(first: 4, latest: 2) == .fewer)    // -2
    #expect(FaceCalibration.classifySpots(first: 4, latest: 3) == .same)     // -1
    #expect(FaceCalibration.classifySpots(first: 1, latest: 2) == .same)     // +1 is not "more"
    #expect(FaceCalibration.classifySpots(first: 0, latest: 2) == .more)
    #expect(FaceCalibration.classifySpots(first: 10, latest: 7) == .fewer)   // a quarter of 10, rounded up, is 3
    #expect(FaceCalibration.classifySpots(first: 10, latest: 8) == .same)
    #expect(FaceCalibration.classifySpots(first: 30, latest: 23) == .same)   // needs 8
    #expect(FaceCalibration.classifySpots(first: 30, latest: 22) == .fewer)
    #expect(FaceCalibration.SpotTrend.allCases.map(\.label) == ["Fewer", "About the same", "More"])
}

// MARK: - Redness baseline (Day 5)

@Test func rednessBaselineNeedsFiveScans() {
    #expect(FaceCalibration(entries: run(4) { _ in redness(40) }).rednessBaseline == nil)
    #expect(FaceCalibration(entries: run(4) { _ in redness(40) }).rednessSpread == nil)
    #expect(FaceCalibration(entries: run(5) { _ in redness(40) }).rednessBaseline == .steady)
    // Four good scans plus one unreadable day is four scans.
    var entries = run(5) { _ in redness(40) }
    entries[2].result.quality.ok = false
    #expect(FaceCalibration(entries: entries).rednessBaseline == nil)
}

@Test func rednessBaselineSplitsOnPopulationStandardDeviationOfTwelve() {
    func baseline(_ values: [Int]) -> FaceCalibration.RednessBaseline? {
        FaceCalibration(entries: run(values.count) { redness(values[$0]) }).rednessBaseline
    }
    #expect(baseline([40, 42, 38, 41, 39]) == .steady)
    #expect(baseline([20, 40, 60, 20, 60]) == .variable)          // std-dev ≈ 17.9
    // Mean 40, deviations 24, -6, -6, -6, -6: variance 720 / 5 = 144, std-dev exactly 12 → variable.
    #expect(baseline([64, 34, 34, 34, 34]) == .variable)
    // One point lower on the outlier: [63, 34, 34, 34, 34] has std-dev 11.6 → steady.
    #expect(baseline([63, 34, 34, 34, 34]) == .steady)

    let exact = FaceCalibration(entries: run(5) { redness([64, 34, 34, 34, 34][$0]) })
    #expect(nearly(exact.rednessSpread ?? -1, 12))
    // Population, not sample: divides by n. (The sample std-dev of these eight numbers is about 2.14.)
    #expect(FaceCalibration.populationStandardDeviation([2, 4, 4, 4, 5, 5, 7, 9]) == 2)
    #expect(FaceCalibration.classifyRedness(spread: 11.99) == .steady)
    #expect(FaceCalibration.classifyRedness(spread: 12) == .variable)
}

@Test func rednessBaselineAveragesNoseAndCheeksPerScan() {
    // Per-scan means: (10 + 20 + 30) / 3 = 20 on every scan → no spread, whatever the zones disagree on.
    let zones: Zones = [.nose: [.redness: 10], .leftCheek: [.redness: 20], .rightCheek: [.redness: 30],
                        .forehead: [.redness: 100], .chin: [.redness: 100]]       // forehead and chin are not part of it
    let steady = FaceCalibration(entries: run(5) { _ in zones })
    #expect(steady.rednessBaseline == .steady)
    #expect(nearly(steady.rednessSpread ?? -1, 0))
    // Scans with no nose or cheeks at all cannot support a baseline.
    #expect(FaceCalibration(entries: run(5) { _ in [.chin: [.redness: 50]] }).rednessBaseline == nil)
}

// MARK: - Excused days and the barrier

@Test func excusedDaysDropARednessSpikeFromTheBaseline() {
    // Five calm days and a spike on the sixth, say after a logged hot shower.
    let values = [40, 42, 38, 41, 39, 95]
    let entries = run(values.count) { redness(values[$0]) }

    let unexcused = FaceCalibration(entries: entries)
    #expect(unexcused.rednessBaseline == .variable)
    #expect(unexcused.barrierSteady == false)

    let excused = FaceCalibration(entries: entries, excusedDays: ["2026-10-06"])
    #expect(excused.rednessBaseline == .steady)
    #expect(nearly(excused.rednessSpread ?? -1, 1.4142135623730951))
    #expect(excused.barrierSteady == true)
    // The excused scan still counts toward every unlock.
    #expect(excused.scanCount == 6)
    #expect(excused.isUnlocked(.rednessBaseline))
    #expect(excused.excusedDays == ["2026-10-06"])
}

@Test func excusedDaysNeedFiveCalmScansToReadRedness() {
    let entries = run(5) { redness([40, 42, 38, 41, 95][$0]) }
    // Five scans open the Day 5 unlock, but with one excused only four are usable.
    let cal = FaceCalibration(entries: entries, excusedDays: ["2026-10-05"])
    #expect(cal.isUnlocked(.rednessBaseline))
    #expect(cal.rednessSpread == nil)
    #expect(cal.rednessBaseline == nil)
    #expect(cal.barrierSteady == nil)
    // A sixth calm scan brings it back.
    let six = FaceCalibration(entries: entries + [entry("2026-10-06", .daily, redness(40))], excusedDays: ["2026-10-05"])
    #expect(six.rednessBaseline == .steady)
    #expect(six.barrierSteady == true)
}

@Test func excusedDaysAcceptTimestampsAndIgnoreGarbage() {
    let cal = FaceCalibration(entries: [], excusedDays: ["2026-10-06T07:00:00Z", "garbage", "2026-02-30", ""])
    #expect(cal.excusedDays == ["2026-10-06"])
    // They never affect the breakout pattern or trends.
    let entries = countedRun(3) { _ in spots(chin: 4) }
    #expect(FaceCalibration(entries: entries, excusedDays: ["2026-10-02"]).breakoutPattern?.area == .chin)
}

@Test func barrierSteadyReadsCheekRednessOnly() {
    func barrier(_ values: [Int], excused: Set<String> = []) -> Bool? {
        let entries = run(values.count) { [.leftCheek: [.redness: values[$0]], .rightCheek: [.redness: values[$0]]] }
        return FaceCalibration(entries: entries, excusedDays: excused).barrierSteady
    }
    #expect(barrier([40, 41, 39, 40]) == nil)                 // four scans: not yet
    #expect(barrier([40, 41, 39, 40, 42]) == true)
    #expect(barrier([20, 40, 60, 20, 60]) == false)           // std-dev ≈ 17.9
    #expect(barrier([64, 34, 34, 34, 34]) == false)           // exactly 12 is not under 12
    #expect(barrier([63, 34, 34, 34, 34]) == true)            // 11.6
    #expect(barrier([40, 41, 39, 40, 42, 98], excused: ["2026-10-06"]) == true)

    // A restless nose with steady cheeks: the whole-face baseline is variable, the barrier is steady.
    let entries = run(6) { i in
        [.nose: [.redness: i.isMultiple(of: 2) ? 0 : 100], .leftCheek: [.redness: 40], .rightCheek: [.redness: 40]]
    }
    let cal = FaceCalibration(entries: entries)
    #expect(cal.rednessBaseline == .variable)
    #expect(cal.barrierSteady == true)
}
