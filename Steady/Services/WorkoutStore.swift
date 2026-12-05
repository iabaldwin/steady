import Foundation
import SwiftUI

@MainActor
final class WorkoutStore: ObservableObject {
    @Published private(set) var events: [WorkoutEvent] = []
    @Published var error: String?
    @Published private(set) var readOnly = false
    @Published private var repSelections: [String: Int] = [:]
    private let url: URL
    var history: WorkoutHistory { WorkoutHistory(events: events) }

    init() {
        url = URL.applicationSupportDirectory.appending(path: "Steady/events.json")
        do {
            if FileManager.default.fileExists(atPath: url.path) {
                events = try JSONDecoder().decode([WorkoutEvent].self, from: Data(contentsOf: url))
            } else {
                try commit(WorkoutHistory.starterEvents())
            }
            if !events.contains(where: { $0.kind == .rename && $0.exerciseID == "standard-situp" }),
               let exercise = history.exercises.first(where: { $0.id == "standard-situp" }) {
                try commit(events + [WorkoutEvent(kind: .rename, exerciseID: exercise.id,
                    name: "Crunches", family: exercise.family, reps: exercise.target)])
            }
            // The original ID belongs to the corrected crunch history. Standard sit-ups
            // remain a separate exercise with no inherited sets or progression.
            if !events.contains(where: { $0.kind == .exercise && $0.exerciseID == "standard-situp-v2" }) {
                try commit(events + [WorkoutEvent(kind: .exercise, exerciseID: "standard-situp-v2",
                    name: "Standard", family: .sitUp, reps: 5)])
            }
        } catch {
            self.error = "Could not load your saved workouts: \(error.localizedDescription). Your file has been preserved."
            readOnly = true
        }
    }
    private func commit(_ updated: [WorkoutEvent]) throws {
        guard !readOnly else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(updated).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        events = updated
    }
    @discardableResult func record(_ event: WorkoutEvent) -> Bool {
        do { try commit(events + [event]); return true }
        catch { self.error = "Could not save: \(error.localizedDescription)"; return false }
    }
    func merge(_ incoming: [WorkoutEvent]) throws {
        var ids = Set(events.map(\.id))
        let additions = incoming.filter { ids.insert($0.id).inserted }
        if !additions.isEmpty { try commit(events + additions) }
    }
    @discardableResult func log(_ exercise: Exercise, reps: Int) -> Bool {
        record(WorkoutEvent(kind: .set, exerciseID: exercise.id, name: exercise.name, family: exercise.family, reps: reps, reference: "adaptive-v1"))
    }
    func loggingReps(for exercise: Exercise) -> Int {
        repSelections[exercise.id]
            ?? history.sets.last(where: { $0.exerciseID == exercise.id })?.reps
            ?? exercise.target
    }
    func selectLoggingReps(_ reps: Int, for exercise: Exercise) {
        repSelections[exercise.id] = min(999, max(0, reps))
    }
    func target(_ exercise: Exercise, reps: Int) {
        record(WorkoutEvent(kind: .target, exerciseID: exercise.id, name: exercise.name, family: exercise.family, reps: reps))
    }
    func refreshDay() { objectWillChange.send() }

    func undo(_ event: WorkoutEvent) {
        record(WorkoutEvent(kind: .undo, exerciseID: event.exerciseID, name: event.name, family: event.family, reps: event.reps, reference: event.id.uuidString))
    }
}
