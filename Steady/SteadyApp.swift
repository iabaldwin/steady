import SwiftUI
import GoogleSignIn

@main
struct SteadyApp: App {
    @StateObject private var store = WorkoutStore()
    @StateObject private var sync = SheetsSync()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(sync)
                .tint(Color(red: 0.16, green: 0.39, blue: 0.31))
                .onOpenURL { GIDSignIn.sharedInstance.handle($0) }
                .task { await sync.restore(store: store) }
                .task(id: phase) {
                    guard phase == .active else { return }
                    while !Task.isCancelled {
                        let now = Date()
                        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))!
                        do { try await Task.sleep(for: .seconds(max(0.1, midnight.timeIntervalSinceNow))) }
                        catch { return }
                        store.refreshDay()
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    store.refreshDay()
                }
                .onChange(of: store.events.count) { _, _ in Task { await sync.sync(store: store) } }
                .onChange(of: phase) { _, value in if value == .active { store.refreshDay(); Task { await sync.sync(store: store) } } }
                .alert("Your workout data", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
                    Button("OK") { store.error = nil }
                } message: { Text(store.error ?? "") }
        }
    }
}
