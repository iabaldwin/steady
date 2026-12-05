import XCTest
@testable import SteadyCore

final class ProgressionTests: XCTestCase {
    var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }
    let start = Date(timeIntervalSince1970: 1_699_920_000) // midnight UTC
    func date(_ day: Int, hour: Int = 0) -> Date {
        start.addingTimeInterval(Double(day * 86400 + hour * 3600))
    }
    func event(_ kind: EventKind, day: Int, reps: Int = 20, hour: Int = 1, reference: String? = nil, exercise: String = "push") -> WorkoutEvent {
        let time = date(day, hour: hour)
        return WorkoutEvent(date: time, day: WorkoutEvent.dayKey(time, calendar: calendar), kind: kind, exerciseID: exercise, name: "Standard", family: .pushUp, reps: reps, reference: reference ?? (kind == .set ? "adaptive-v1" : ""))
    }
    func history(_ events: [WorkoutEvent], day: Int, hour: Int = 12) -> WorkoutHistory {
        WorkoutHistory(events: events, now: date(day, hour: hour), calendar: calendar)
    }
    func testSuccessChangesPreviewButWaitsUntilMidnight() {
        let events = [event(.exercise, day: 0), event(.set, day: 1)]
        let today = history(events, day: 1)
        XCTAssertEqual(today.exercises[0].target, 20)
        XCTAssertEqual(today.tomorrowTarget(for: today.exercises[0]), 22)
        XCTAssertEqual(history(events, day: 2, hour: 0).exercises[0].target, 22)
    }
    func testBestSingleSetNotDailyTotalAndOnlyOneIncrease() {
        let base = [event(.exercise, day: 0)]
        let smallSets = [event(.set, day: 1, reps: 10), event(.set, day: 1, reps: 10, hour: 2)]
        XCTAssertEqual(history(base + smallSets, day: 2).exercises[0].target, 18)
        let goodSets = [event(.set, day: 1, reps: 20), event(.set, day: 1, reps: 40, hour: 2)]
        XCTAssertEqual(history(base + goodSets, day: 2).exercises[0].target, 22)
    }
    func testLaterSuccessReplacesEarlierMiss() {
        let events = [event(.exercise, day: 0), event(.set, day: 1, reps: 10), event(.set, day: 1, hour: 3)]
        let early = history(events, day: 1, hour: 2)
        XCTAssertEqual(early.tomorrowTarget(for: early.exercises[0]), 18)
        let later = history(events, day: 1, hour: 4)
        XCTAssertEqual(later.tomorrowTarget(for: later.exercises[0]), 22)
    }
    func testThresholdRoundingAndGoalCap() {
        XCTAssertEqual(WorkoutHistory.nextTarget(20, best: 19), 20)
        XCTAssertEqual(WorkoutHistory.nextTarget(20, best: 18), 18)
        XCTAssertEqual(WorkoutHistory.nextTarget(25, best: 22), 22)
        XCTAssertEqual(WorkoutHistory.nextTarget(22, best: 22), 25)
        XCTAssertEqual(WorkoutHistory.nextTarget(5, best: 5), 7)
        XCTAssertEqual(WorkoutHistory.nextTarget(99, best: 99), 100)
        XCTAssertEqual(WorkoutHistory.nextTarget(100, best: 100), 100)
        XCTAssertEqual(WorkoutHistory.nextTarget(1, best: 0), 1)
    }
    func testConsecutiveDaysCompoundAndRestDoesNotPenalize() {
        let events = [event(.exercise, day: 0), event(.set, day: 1), event(.set, day: 2, reps: 22), event(.set, day: 3, reps: 25)]
        XCTAssertEqual(history(events, day: 4).exercises[0].target, 28)
        XCTAssertEqual(history(events, day: 40).exercises[0].target, 28)
    }
    func testUndoRecomputesFromRemainingBest() {
        let good = event(.set, day: 1)
        let events = [event(.exercise, day: 0), event(.set, day: 1, reps: 10), good, event(.undo, day: 2, reference: good.id.uuidString)]
        XCTAssertEqual(history(events, day: 3).exercises[0].target, 18)
        let only = [event(.exercise, day: 0), good, event(.undo, day: 2, reference: good.id.uuidString)]
        XCTAssertEqual(history(only, day: 3).exercises[0].target, 20)
    }
    func testManualTargetResetsBaselineEvenDuringDay() {
        let events = [event(.exercise, day: 0), event(.set, day: 1), event(.target, day: 1, reps: 30, hour: 2)]
        let h = history(events, day: 1)
        XCTAssertEqual(h.exercises[0].target, 30)
        XCTAssertNil(h.bestToday(for: h.exercises[0]))
        XCTAssertEqual(history(events, day: 2).exercises[0].target, 30)
        XCTAssertEqual(history(events + [event(.set, day: 1, reps: 30, hour: 3)], day: 2).exercises[0].target, 33)
    }
    func testOldLogsEstablishBaseline() {
        let h = history([event(.exercise, day: 0), event(.set, day: 1, reference: "")], day: 2)
        XCTAssertEqual(h.sets.count, 1)
        XCTAssertEqual(h.exercises[0].target, 22)
    }
    func testExistingThirtyThenThirtyFiveBecomesThirtyNine() {
        let events = [event(.exercise, day: 0, reps: 5),
                      event(.set, day: 1, reps: 30, reference: ""),
                      event(.set, day: 1, reps: 30, hour: 2, reference: ""),
                      event(.set, day: 2, reps: 35, reference: ""),
                      event(.set, day: 2, reps: 35, hour: 2, reference: "")]
        XCTAssertEqual(history(events, day: 3).exercises[0].target, 39)
        XCTAssertEqual(history(events, day: 9).exercises[0].target, 39)
        XCTAssertEqual(history(events + [event(.set, day: 3, reps: 39)], day: 4).exercises[0].target, 43)
        XCTAssertEqual(history(events + [event(.target, day: 3, reps: 25)], day: 4).exercises[0].target, 25)
    }
    func testLegacyUndoAndUntouchedVariations() {
        let logged = event(.set, day: 1, reps: 35, reference: "")
        let events = [event(.exercise, day: 0, reps: 5), logged,
                      event(.exercise, day: 0, reps: 5, exercise: "sit")]
        let h = history(events, day: 2)
        XCTAssertEqual(h.exercises.first { $0.id == "push" }?.target, 39)
        XCTAssertEqual(h.exercises.first { $0.id == "sit" }?.target, 5)
        let undone = history(events + [event(.undo, day: 2, reference: logged.id.uuidString)], day: 3)
        XCTAssertEqual(undone.exercises.first { $0.id == "push" }?.target, 5)
    }
    func testRenamePreservesAllHistoryTargetsAndUndo() throws {
        let set = event(.set, day: 1, reps: 35, reference: "")
        let original = [event(.exercise, day: 0), set]
        var rename = event(.rename, day: 2)
        rename.name = "Crunches"
        let before = history(original, day: 3)
        let after = history(original + [rename], day: 3)
        XCTAssertEqual(after.exercises[0].name, "Crunches")
        XCTAssertEqual(after.exercises[0].target, before.exercises[0].target)
        XCTAssertEqual(after.exercises[0].targetSince, before.exercises[0].targetSince)
        XCTAssertEqual(after.sets[0].name, "Crunches")
        XCTAssertEqual(after.sets[0].id, set.id)
        XCTAssertEqual(after.sets[0].reps, set.reps)
        XCTAssertEqual(try WorkoutEvent(row: rename.row), rename)
        XCTAssertTrue(history(original + [rename, event(.undo, day: 2, reference: set.id.uuidString)], day: 3).sets.isEmpty)
    }
    func testReinstallSeedsDoNotOverwriteRestoredTarget() {
        let h = history([event(.exercise, day: 0), event(.target, day: 1, reps: 30), event(.exercise, day: 2)], day: 3)
        XCTAssertEqual(h.exercises[0].target, 30)
    }
    func testVariationsStayIndependent() {
        let h = history([event(.exercise, day: 0), event(.exercise, day: 0, exercise: "sit"), event(.set, day: 1)], day: 2)
        XCTAssertEqual(h.exercises.first { $0.id == "push" }?.target, 22)
        XCTAssertEqual(h.exercises.first { $0.id == "sit" }?.target, 20)
    }
    func testSheetRoundTripIncludingZeroAndPolicyMarker() throws {
        for value in [event(.set, day: 1), event(.set, day: 1, reps: 0)] {
            XCTAssertEqual(try WorkoutEvent(row: value.row), value)
        }
        XCTAssertThrowsError(try WorkoutEvent(row: ["broken"]))
        XCTAssertThrowsError(try WorkoutEvent(row: event(.target, day: 1, reps: 0).row))
        var bad = event(.set, day: 1).row; bad[7] = "-5"
        XCTAssertThrowsError(try WorkoutEvent(row: bad))
    }
    func testMidnightUsesLocalCalendarAcrossDST() {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let midnight = local.date(from: DateComponents(year: 2026, month: 11, day: 2))!
        let seed = WorkoutEvent(date: midnight.addingTimeInterval(-90000), kind: .exercise, exerciseID: "push", name: "Standard", family: .pushUp, reps: 20)
        let time = midnight.addingTimeInterval(-3600)
        let set = WorkoutEvent(date: time, day: WorkoutEvent.dayKey(time, calendar: local), kind: .set, exerciseID: "push", name: "Standard", family: .pushUp, reps: 20, reference: "adaptive-v1")
        XCTAssertEqual(WorkoutHistory(events: [seed, set], now: midnight.addingTimeInterval(-1), calendar: local).exercises[0].target, 20)
        XCTAssertEqual(WorkoutHistory(events: [seed, set], now: midnight, calendar: local).exercises[0].target, 22)
    }
}
