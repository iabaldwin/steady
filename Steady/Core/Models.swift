import Foundation

enum Family: String, Codable, CaseIterable, Identifiable {
    case pushUp = "Push-ups", sitUp = "Sit-ups"
    var id: String { rawValue }
}

enum EventKind: String, Codable { case exercise, target, set, undo, rename }

// Immutable events make retries safe and keep an inspectable audit trail in Sheets.
struct WorkoutEvent: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var date: Date = Date()
    var day: String = Self.dayKey(Date())
    var kind: EventKind
    var exerciseID: String
    var name: String
    var family: Family
    var reps: Int
    var reference: String = ""

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static let headers = ["event_id", "timestamp_utc", "local_day", "event", "exercise_id", "variation", "family", "reps", "undo_event_id"]
    var row: [String] {
        [id.uuidString, ISO8601DateFormatter().string(from: date), day, kind.rawValue, exerciseID, name, family.rawValue, String(reps), reference]
    }
    init(id: UUID = UUID(), date: Date = Date(), day: String? = nil, kind: EventKind, exerciseID: String, name: String, family: Family, reps: Int, reference: String = "") {
        self.id = id; self.date = date; self.day = day ?? Self.dayKey(date)
        self.kind = kind; self.exerciseID = exerciseID; self.name = name
        self.family = family; self.reps = reps; self.reference = reference
    }
    init(row: [String]) throws {
        guard row.count >= 8, let id = UUID(uuidString: row[0]),
              let date = ISO8601DateFormatter().date(from: row[1]),
              let kind = EventKind(rawValue: row[3]), let family = Family(rawValue: row[6]),
              let reps = Int(row[7]), (0...999).contains(reps), (reps > 0 || kind == .set || kind == .undo), !row[4].isEmpty, !row[5].isEmpty else {
            throw ModelError.invalidRow
        }
        self.init(id: id, date: date, day: row[2], kind: kind, exerciseID: row[4], name: row[5], family: family, reps: reps, reference: row.count > 8 ? row[8] : "")
    }
}
enum ModelError: LocalizedError {
    case invalidRow
    var errorDescription: String? { "A row in the Events sheet is invalid. Restore its original values before syncing." }
}

struct Exercise: Identifiable {
    let id: String
    let name: String
    let family: Family
    let target: Int
    let targetSince: Date
}

struct WorkoutHistory {
    var events: [WorkoutEvent]
    var now: Date = Date()
    var calendar: Calendar = .current
    var ordered: [WorkoutEvent] {
        events.filter { $0.date <= now }.sorted { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date }
    }
    var renamedExercises: [String: String] {
        var names: [String: String] = [:]
        for event in ordered where event.kind == .rename { names[event.exerciseID] = event.name }
        return names
    }
    var exercises: [Exercise] {
        var values: [String: Exercise] = [:]
        for event in ordered where event.kind == .exercise || event.kind == .target {
            if event.kind == .exercise && values[event.exerciseID] != nil { continue }
            values[event.exerciseID] = Exercise(id: event.exerciseID, name: event.name, family: event.family, target: event.reps, targetSince: event.date)
        }
        let explicitTargets = Set(ordered.filter { $0.kind == .target }.map(\.exerciseID))
        let activeSets = sets
        let today = WorkoutEvent.dayKey(now, calendar: calendar)
        let adapted = values.values.map { exercise in
            let days = Dictionary(grouping: activeSets.filter {
                $0.exerciseID == exercise.id &&
                $0.date >= exercise.targetSince && $0.date <= now && $0.day < today
            }, by: \.day)
            var target = exercise.target
            for day in days.keys.sorted() {
                let logged = days[day]!
                let best = logged.map(\.reps).max()!
                // Pre-adaptive logs establish ability instead of inheriting the placeholder 5.
                // An explicit manual target always wins over this inferred baseline.
                let baseline = !explicitTargets.contains(exercise.id) && logged.contains { $0.reference.isEmpty }
                    ? max(1, best) : target
                target = Self.nextTarget(baseline, best: best)
            }
            return Exercise(id: exercise.id, name: renamedExercises[exercise.id] ?? exercise.name, family: exercise.family,
                            target: target, targetSince: exercise.targetSince)
        }
        let used = Set(activeSets.map(\.exerciseID))
        return adapted.sorted {
            if $0.family != $1.family { return $0.family.rawValue < $1.family.rawValue }
            if used.contains($0.id) != used.contains($1.id) { return used.contains($0.id) }
            if $0.name != $1.name { return $0.name < $1.name }
            return $0.id < $1.id
        }
    }
    var sets: [WorkoutEvent] {
        let undone = Set(ordered.filter { $0.kind == .undo }.map(\.reference))
        let names = renamedExercises
        return ordered.filter { $0.kind == .set && !undone.contains($0.id.uuidString) }.map {
            var set = $0
            set.name = names[set.exerciseID] ?? set.name
            return set
        }
    }
    // All active sets count, including workouts recorded before adaptive progression.
    func bestToday(for exercise: Exercise) -> Int? {
        let today = WorkoutEvent.dayKey(now, calendar: calendar)
        return sets.filter {
            $0.exerciseID == exercise.id &&
            $0.day == today && $0.date >= exercise.targetSince && $0.date <= now
        }.map(\.reps).max()
    }
    func tomorrowTarget(for exercise: Exercise) -> Int {
        bestToday(for: exercise).map { Self.nextTarget(exercise.target, best: $0) } ?? exercise.target
    }
    static func nextTarget(_ target: Int, best: Int) -> Int {
        if best >= target {
            return min(100, target + max(2, (target + 9) / 10))
        }
        if best * 10 > target * 9 { return target }
        return max(1, min(100, target * 9 / 10))
    }
    static func starterEvents(now: Date = Date()) -> [WorkoutEvent] {
        [("standard-pushup", "Standard", Family.pushUp), ("knee-pushup", "Knee", .pushUp),
         ("incline-pushup", "Incline", .pushUp), ("decline-pushup", "Decline", .pushUp),
         ("standard-situp", "Crunches", .sitUp), ("standard-situp-v2", "Standard", .sitUp),
         ("butterfly-situp", "Butterfly", .sitUp)]
            .map { WorkoutEvent(date: now, kind: .exercise, exerciseID: $0.0, name: $0.1, family: $0.2, reps: 5) }
    }
}

extension Exercise {
    var displayName: String { name == "Crunches" ? name : "\(name) \(family.rawValue.lowercased())" }
}
extension WorkoutEvent {
    var displayName: String { name == "Crunches" ? name : "\(name) \(family.rawValue.lowercased())" }
}
