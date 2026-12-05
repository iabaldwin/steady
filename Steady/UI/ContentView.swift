import SwiftUI
import GoogleSignInSwift

struct ContentView: View {
    var body: some View {
        TabView {
            TodayView().tabItem { Label("Today", systemImage: "sun.max") }
            HistoryView().tabItem { Label("History", systemImage: "chart.xyaxis.line") }
            SettingsView().tabItem { Label("Settings", systemImage: "slider.horizontal.3") }
        }
    }
}

struct TodayView: View {
    @EnvironmentObject private var store: WorkoutStore
    @EnvironmentObject private var sync: SheetsSync
    @State private var family: Family = .pushUp
    @State private var editing: Exercise?
    @State private var adding = false
    private var today: [WorkoutEvent] { store.history.sets.filter { $0.day == WorkoutEvent.dayKey(Date()) } }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased())
                            .font(.caption.weight(.semibold)).tracking(1.5).foregroundStyle(.secondary)
                        Text("Today’s targets")
                            .font(.system(.largeTitle, design: .serif).weight(.medium))
                        Text("\(today.count) sets  ·  \(today.reduce(0) { $0 + $1.reps }) reps today")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Picker("Exercise family", selection: $family) {
                        ForEach(Family.allCases) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                    ForEach(store.history.exercises.filter { $0.family == family }) { exercise in
                        ExerciseCard(exercise: exercise, edit: { editing = exercise })
                    }
                    Button { adding = true } label: { Label("Add a variation", systemImage: "plus") }
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                    Text("Your pace, always. Rest days don’t reset your progress.")
                        .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    Label(sync.message, systemImage: sync.connected ? "icloud" : "iphone")
                        .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }.padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Steady").navigationBarTitleDisplayMode(.inline)
            .sheet(item: $editing) { ExerciseEditor(exercise: $0) }
            .sheet(isPresented: $adding) { ExerciseEditor(exercise: nil) }
        }
    }
}

struct ExerciseCard: View {
    @EnvironmentObject private var store: WorkoutStore
    let exercise: Exercise
    let edit: () -> Void
    private var reps: Int {
        get { store.loggingReps(for: exercise) }
        nonmutating set { store.selectLoggingReps(newValue, for: exercise) }
    }
    @State private var details = false
    private var sets: [WorkoutEvent] { store.history.sets.filter { $0.exerciseID == exercise.id && $0.day == WorkoutEvent.dayKey(Date()) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text(exercise.name).font(.title3.weight(.semibold))
                Spacer()
                Button { details = true } label: {
                    Image(systemName: "info.circle").frame(width: 44, height: 44)
                }.foregroundStyle(.secondary).accessibilityLabel("Progression details")
            }
            TargetSummary(exercise: exercise, edit: edit)
            HStack(spacing: 12) {
                Button { reps = max(0, reps - 1) } label: {
                    Image(systemName: "minus").font(.headline).frame(width: 44, height: 48)
                }.buttonStyle(.bordered).disabled(reps <= 0).accessibilityLabel("Log one fewer rep")
                Button {
                    store.log(exercise, reps: reps)
                } label: {
                    Text("Log \(reps) reps").font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                }.buttonStyle(.borderedProminent).disabled(store.readOnly)
                    .sensoryFeedback(.success, trigger: sets.count)
                Button { reps = min(999, reps + 1) } label: {
                    Image(systemName: "plus").font(.headline).frame(width: 44, height: 48)
                }.buttonStyle(.bordered).disabled(reps >= 999).accessibilityLabel("Log one more rep")
            }
            if let last = sets.last {
                HStack {
                    Label("\(sets.count) sets today", systemImage: "checkmark.circle.fill")
                        .font(.caption).foregroundStyle(Color.accentColor)
                    Spacer()
                    Button("Undo") { store.undo(last) }.font(.caption)
                }
            }

        }
        .padding(20).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24))
        .sheet(isPresented: $details) { TargetDetails(exercise: exercise) }
    }
}

struct TargetSummary: View {
    @EnvironmentObject private var store: WorkoutStore
    let exercise: Exercise
    let edit: () -> Void
    var body: some View {
        let best = store.history.bestToday(for: exercise)
        let next = store.history.tomorrowTarget(for: exercise)
        VStack(spacing: 20) {
            HStack(spacing: 12) {
                Button(action: edit) {
                    VStack(spacing: 8) {
                        ZStack {
                            Circle().fill(Color.accentColor.opacity(0.09))
                            Circle().strokeBorder(Color.accentColor.opacity(0.3), lineWidth: 2)
                            VStack(spacing: 0) {
                                Text("\(exercise.target)").font(.system(size: 46, weight: .semibold, design: .rounded)).minimumScaleFactor(0.6)
                                Text("in one set").font(.caption)
                            }.padding(8)
                        }.frame(width: 112, height: 112)
                        Label("Today", systemImage: "pencil").font(.caption.weight(.semibold))
                    }
                }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
                    .accessibilityLabel("Today's target: \(exercise.target) in one set. Edit target")
                VStack(spacing: 6) {
                    Image(systemName: next > exercise.target ? "arrow.up.right" : next < exercise.target ? "arrow.down.right" : "arrow.right")
                        .font(.title3.weight(.light))
                    Text(next == exercise.target ? "Hold" : String(format: "%+d", next - exercise.target))
                        .font(.caption.weight(.medium))
                }.foregroundStyle(.secondary).frame(maxWidth: .infinity).accessibilityHidden(true)
                VStack(spacing: 8) {
                    ZStack {
                        Circle().strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [4, 5])).foregroundStyle(Color.secondary.opacity(0.35))
                        VStack(spacing: 0) {
                            Text("\(next)").font(.system(size: 40, weight: .medium, design: .rounded)).minimumScaleFactor(0.6)
                            Text("in one set").font(.caption)
                        }.foregroundStyle(.secondary).padding(8)
                    }.frame(width: 100, height: 100).padding(.vertical, 6)
                    Text("Tomorrow").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }.accessibilityElement(children: .ignore)
                    .accessibilityLabel("Tomorrow's target based on today's best set: \(next)")
            }
            HStack {
                Label(best.map { "Best today: \($0)" } ?? "Log your first set", systemImage: best.map { $0 >= exercise.target } == true ? "checkmark.circle.fill" : "circle")
                Spacer()
                Text("Goal: 100 in one set")
            }.font(.caption).foregroundStyle(.secondary)
            ProgressView(value: Double(min(best ?? 0, 100)), total: 100)
                .accessibilityLabel("Today's best toward 100 reps")
        }
    }
}

struct TargetDetails: View {
    @Environment(\.dismiss) private var dismiss
    let exercise: Exercise
    var body: some View {
        NavigationStack {
            List {
                Section("Tomorrow's target") {
                    Label("Hit today's target: +10%", systemImage: "arrow.up.right")
                    Label("Miss by less than 10%: hold", systemImage: "arrow.right")
                    Label("Miss by 10% or more: −10%", systemImage: "arrow.down.right")
                }
                Section("One day, one adjustment") {
                    Text("Your best single set decides tomorrow's target. Extra sets never add together. Increases round up, with at least 2 extra reps; reductions round down, with a minimum target of 1.")
                    Text("Today's target stays fixed until local midnight. A better set later today can change tomorrow's preview. Days without logs leave the target unchanged.")
                    Text("Targets stop at 100 in one set. Each variation progresses independently. Undo recalculates targets; tap Today's circle to set a new starting point.")
                }.font(.subheadline).foregroundStyle(.secondary)
            }
            .navigationTitle("Daily progression").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.presentationDetents([.medium, .large])
    }
}

struct ExerciseEditor: View {
    @EnvironmentObject private var store: WorkoutStore
    @Environment(\.dismiss) private var dismiss
    let exercise: Exercise?
    @State private var name = ""
    @State private var family: Family = .pushUp
    @State private var target = 5
    var body: some View {
        NavigationStack {
            Form {
                if exercise == nil {
                    TextField("Variation name", text: $name)
                    Picker("Exercise", selection: $family) { ForEach(Family.allCases) { Text($0.rawValue).tag($0) } }
                }
                Section {
                    Stepper("\(target) reps per set", value: $target, in: 1...100)
                } header: { Text("Your starting point") } footer: {
                    Text("Set your target for one set. Saving starts a new baseline; only sets logged afterward affect progression. The goal is 100 in one set.")
                }
            }
            .navigationTitle(exercise?.name ?? "New variation").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let event = WorkoutEvent(kind: exercise == nil ? .exercise : .target, exerciseID: exercise?.id ?? UUID().uuidString, name: exercise?.name ?? name.trimmingCharacters(in: .whitespacesAndNewlines), family: exercise?.family ?? family, reps: target)
                        if store.record(event) { dismiss() }
                    }.disabled(store.readOnly || (exercise == nil && name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                }
            }
            .onAppear { target = min(100, exercise?.target ?? 5) }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: WorkoutStore
    @EnvironmentObject private var sync: SheetsSync
    @State private var showingConnection = false
    var body: some View {
        NavigationStack {
            Form {
                Section("Google Sheets") {
                    Label(sync.message, systemImage: sync.connected ? "icloud" : "iphone")
                    if !sync.connected || sync.sheetID.isEmpty {
                        Button {
                            showingConnection = true
                        } label: {
                            Label("Connect Google Sheets", systemImage: "link")
                                .font(.headline).padding(.vertical, 6)
                        }.disabled(sync.busy)
                        Text("Back up your workouts to your private spreadsheet.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Button("Sync now") { Task { await sync.sync(store: store) } }.disabled(sync.busy)
                        Button("Disconnect Google") { sync.disconnect() }.disabled(sync.busy)
                    }
                    if let url = sync.sheetURL { Link("Open workout spreadsheet", destination: url) }
                }
                Section("Daily progression") {
                    Text("Your best single set each day determines tomorrow’s target: hit it for +10% (minimum +2), miss by less than 10% to hold, or miss by 10% or more for −10%.")
                    Text("Targets change at local midnight and stop at 100 in one set. Each variation is independent. Days without logs leave targets unchanged.")
                }
                Section("Your data") {
                    Text("Sets save on this iPhone immediately. When connected, Steady syncs on launch, when you return to the app, and after changes. Use Sync now to retry a failed connection.")
                    Text("The sheet keeps an audit trail of sets, target changes, and undos. Inspect or chart it freely; edit workouts in the app. Editing existing sheet rows is not imported back into this iPhone.")
                }.font(.subheadline)
            }.navigationTitle("Settings")
                .sheet(isPresented: $showingConnection) { GoogleConnectionView() }
        }
    }
}

struct GoogleConnectionView: View {
    @EnvironmentObject private var store: WorkoutStore
    @EnvironmentObject private var sync: SheetsSync
    @Environment(\.dismiss) private var dismiss
    @State private var existingID = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Image(systemName: sync.configured ? "tablecells" : "wrench.and.screwdriver")
                            .font(.largeTitle).foregroundStyle(Color.accentColor)
                        Text(sync.configured ? "Your workouts, backed up." : "One-time setup needed")
                            .font(.title2.weight(.semibold))
                        Text(sync.configured
                             ? "Connect your Google account to save workouts in a private spreadsheet."
                             : "This build needs a Google app ID before sign-in can open. Your workouts are still saved on this iPhone.")
                            .foregroundStyle(.secondary)
                    }.padding(.vertical, 12)
                }
                if sync.configured {
                    if sync.sheetID.isEmpty {
                        DisclosureGroup("Restore an existing journal") {
                            TextField("Spreadsheet ID", text: $existingID)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                            Text("Leave empty to create a new journal.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Section {
                        GoogleSignInButton {
                            Task {
                                await sync.connect(store: store, existingID: existingID)
                                if sync.connected && !sync.sheetID.isEmpty { dismiss() }
                            }
                        }.disabled(sync.busy)
                        if sync.busy { ProgressView("Connecting…") }
                        Text(sync.message).font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        DisclosureGroup("App setup instructions") {
                            Text("Create a Google iOS OAuth client for com.ianbaldwin.Steady, then run this in the Steady project folder:")
                                .font(.subheadline)
                            Text("make configure-google").font(.system(.subheadline, design: .monospaced)).textSelection(.enabled)
                            Text("Paste the client ID when prompted, then run make run to rebuild. The README includes Google Cloud setup steps.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Connect Google Sheets").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.disabled(sync.busy) } }
        }.interactiveDismissDisabled(sync.busy)
    }
}
