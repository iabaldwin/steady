import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var store: WorkoutStore
    @State private var selected = "all"
    @State private var month = Calendar.current.dateInterval(of: .month, for: Date())!.start
    @State private var selectedDay = WorkoutEvent.dayKey(Date())
    private let green = Color(red: 0.16, green: 0.39, blue: 0.31)
    private var calendar: Calendar { .current }
    private var sets: [WorkoutEvent] { store.history.sets.filter { selected == "all" || $0.exerciseID == selected } }
    private var dailySets: [String: [WorkoutEvent]] { Dictionary(grouping: sets, by: \.day) }
    private var dates: [Date] {
        (calendar.range(of: .day, in: .month, for: month) ?? 1..<1).compactMap {
            calendar.date(byAdding: .day, value: $0 - 1, to: month)
        }
    }
    private var leadingBlanks: Int { (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7 }
    private var monthSets: [WorkoutEvent] {
        let keys = Set(dates.map { WorkoutEvent.dayKey($0) })
        return sets.filter { keys.contains($0.day) }
    }
    private var currentMonth: Date { calendar.dateInterval(of: .month, for: Date())!.start }
    private var chosenDate: Date { dates.first { WorkoutEvent.dayKey($0) == selectedDay } ?? month }
    private func intensity(_ reps: Int) -> Double {
        switch reps {
        case 1..<25: return 0.2
        case 25..<50: return 0.4
        case 50..<100: return 0.65
        case 100...: return 1
        default: return 0
        }
    }
    private func moveMonth(_ offset: Int) {
        guard let next = calendar.date(byAdding: .month, value: offset, to: month) else { return }
        month = next
        let keys = Set(dates.map { WorkoutEvent.dayKey($0) })
        selectedDay = sets.last(where: { keys.contains($0.day) })?.day ?? WorkoutEvent.dayKey(next)
    }
    var body: some View {
        NavigationStack {
            List {
                Picker("Variation", selection: $selected) {
                    Text("All variations").tag("all")
                    ForEach(store.history.exercises) { Text("\($0.displayName)").tag($0.id) }
                }
                Section {
                    VStack(spacing: 18) {
                        HStack {
                            Button { moveMonth(-1) } label: {
                                Image(systemName: "chevron.left").frame(width: 44, height: 44)
                            }.accessibilityLabel("Previous month")
                            Spacer(minLength: 0)
                            Text(month.formatted(.dateTime.month(.wide).year())).font(.headline)
                            Spacer(minLength: 0)
                            Button { moveMonth(1) } label: {
                                Image(systemName: "chevron.right").frame(width: 44, height: 44)
                            }.disabled(month >= currentMonth).accessibilityLabel("Next month")
                        }
                        calendarGrid
                        HStack(spacing: 5) {
                            Text("Fewer").padding(.trailing, 3)
                            ForEach([0.0, 0.2, 0.4, 0.65, 1.0], id: \.self) { level in
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(level == 0 ? Color(.tertiarySystemFill) : green.opacity(level))
                                    .frame(width: 14, height: 14)
                            }
                            Text("More reps").padding(.leading, 3)
                            Spacer()
                            Button("Today") {
                                month = currentMonth
                                selectedDay = WorkoutEvent.dayKey(Date())
                            }
                        }.font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Label("\(Set(monthSets.map(\.day)).count) active days", systemImage: "calendar")
                            Spacer()
                            Text("\(monthSets.reduce(0) { $0 + $1.reps }) reps")
                        }.font(.subheadline).foregroundStyle(.secondary)
                    }.padding(.vertical, 4)
                }.buttonStyle(.borderless)
                Section {
                    let logged = dailySets[selectedDay] ?? []
                    if logged.isEmpty {
                        Label("No sets logged for this day", systemImage: "leaf")
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Text("\(logged.count) sets · \(logged.reduce(0) { $0 + $1.reps }) reps · best set \(logged.map(\.reps).max() ?? 0)")
                            .font(.subheadline).foregroundStyle(.secondary)
                        ForEach(logged.reversed()) { event in
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("\(event.displayName)").font(.headline)
                                    Text(event.date.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(event.reps)").font(.title2.monospacedDigit())
                            }.swipeActions { Button("Undo", role: .destructive) { store.undo(event) } }
                        }
                    }
                } header: {
                    Text(chosenDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                } footer: {
                    Text("Tap a day to see its sets. Swipe a set to undo.")
                }
            }.navigationTitle("Your history")
        }
    }
    private var calendarGrid: some View {
        let grouped = dailySets
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 7), spacing: 7) {
            ForEach(0..<7, id: \.self) { index in
                Text(calendar.veryShortStandaloneWeekdaySymbols[(calendar.firstWeekday - 1 + index) % 7])
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
            ForEach(0..<leadingBlanks, id: \.self) { _ in
                Color.clear.frame(height: 40).accessibilityHidden(true)
            }
            ForEach(dates, id: \.self) { date in
                let key = WorkoutEvent.dayKey(date)
                let logged = grouped[key] ?? []
                let total = logged.reduce(0) { $0 + $1.reps }
                let level = intensity(total)
                let future = date > calendar.startOfDay(for: Date())
                Button { selectedDay = key } label: {
                    Text("\(calendar.component(.day, from: date))")
                        .font(.callout.weight(key == selectedDay ? .bold : .medium))
                        .foregroundStyle(level >= 0.65 ? Color.white : Color.primary)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(level == 0 ? Color(.tertiarySystemFill) : green.opacity(level), in: RoundedRectangle(cornerRadius: 9))
                        .overlay {
                            if key == selectedDay {
                                RoundedRectangle(cornerRadius: 9).strokeBorder(green, lineWidth: 2)
                                    .padding(-2)
                            }
                        }
                        .opacity(future ? 0.25 : 1)
                }.buttonStyle(.plain).disabled(future)
                    .accessibilityLabel("\(date.formatted(date: .complete, time: .omitted)), \(total) reps, \(logged.count) sets")
                    .accessibilityAddTraits(key == selectedDay ? .isSelected : [])
            }
        }
    }
}
