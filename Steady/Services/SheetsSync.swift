import Foundation
import UIKit
import GoogleSignIn

@MainActor
final class SheetsSync: ObservableObject {
    @Published private(set) var busy = false
    @Published private(set) var connected = false
    @Published var message = "Saved on this iPhone"
    @Published private(set) var sheetID: String = UserDefaults.standard.string(forKey: "sheetID") ?? ""
    private let scope = "https://www.googleapis.com/auth/drive.file"
    var configured: Bool {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String else { return false }
        return id.hasSuffix(".apps.googleusercontent.com") && !id.contains("YOUR_")
    }
    var sheetURL: URL? { sheetID.isEmpty ? nil : URL(string: "https://docs.google.com/spreadsheets/d/\(sheetID)/edit") }
    func restore(store: WorkoutStore) async {
        guard configured else { return }
        do {
            let user = try await GIDSignIn.sharedInstance.restorePreviousSignIn()
            try validateAccount(user)
            connected = true
            await sync(store: store)
        } catch { message = "Saved on this iPhone · connect Google to sync" }
    }
    private func validateAccount(_ user: GIDGoogleUser) throws {
        if let previous = UserDefaults.standard.string(forKey: "googleUserID"), previous != user.userID {
            GIDSignIn.sharedInstance.signOut()
            throw SyncError.message("Sign in with the Google account originally connected to this app.")
        }
    }
    func connect(store: WorkoutStore, existingID: String) async {
        guard !busy, configured else { return }
        busy = true
        do {
            guard var controller = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive })?.windows.first(where: \.isKeyWindow)?.rootViewController else {
                throw SyncError.message("Could not open Google sign-in. Try again.")
            }
            while let presented = controller.presentedViewController { controller = presented }
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: controller, hint: nil, additionalScopes: [scope])
            try validateAccount(result.user)
            UserDefaults.standard.set(result.user.userID, forKey: "googleUserID")
            connected = true
            if sheetID.isEmpty {
                let candidate = existingID.trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidate.isEmpty {
                    guard candidate.range(of: "^[a-zA-Z0-9_-]+$", options: .regularExpression) != nil else {
                        throw SyncError.message("Enter the spreadsheet ID from its URL, not the full link.")
                    }
                    // Verify the existing workbook before saving its identity.
                    _ = try await readEvents(id: candidate)
                    saveSheet(candidate)
                } else {
                    let columns = WorkoutEvent.headers.map { ["userEnteredValue": ["stringValue": $0]] }
                    let body: [String: Any] = ["properties": ["title": "Steady · Workout journal"], "sheets": [[
                        "properties": ["title": "Events", "gridProperties": ["frozenRowCount": 1]],
                        "data": [["rowData": [["values": columns]]]]
                    ]]]
                    let response = try await request(path: "", method: "POST", body: body)
                    guard let id = response["spreadsheetId"] as? String else { throw SyncError.message("Google returned no spreadsheet ID.") }
                    saveSheet(id)
                }
            }
            busy = false
            await sync(store: store)
        } catch { busy = false; message = "Google sync: \(error.localizedDescription)" }
    }
    private func saveSheet(_ id: String) {
        UserDefaults.standard.set(id, forKey: "sheetID")
        sheetID = id
    }
    func disconnect() {
        GIDSignIn.sharedInstance.signOut()
        connected = false
        message = "Saved on this iPhone · Google disconnected"
    }
    func sync(store: WorkoutStore) async {
        guard connected, !busy, !sheetID.isEmpty, !store.readOnly else { return }
        busy = true
        message = "Syncing…"
        defer { busy = false }
        do {
            let remote = try await readEvents(id: sheetID)
            try store.merge(remote)
            var known = Set(remote.map(\.id))
            // Re-check after each await so sets logged while a request is in flight also get uploaded.
            while true {
                let missing = Array(store.events.filter { !known.contains($0.id) }.prefix(500))
                if missing.isEmpty { break }
                _ = try await request(path: "/\(sheetID)/values/Events!A:I:append?valueInputOption=RAW&insertDataOption=INSERT_ROWS", method: "POST", body: ["values": missing.map(\.row)])
                known.formUnion(missing.map(\.id))
            }
            message = "All workouts synced"
        } catch {
            message = "Saved on iPhone · sync needs retry: \(error.localizedDescription)"
        }
    }
    private func readEvents(id: String) async throws -> [WorkoutEvent] {
        let response = try await request(path: "/\(id)/values/Events!A:I", method: "GET")
        guard let rows = response["values"] as? [[Any]],
              let header = rows.first?.map({ String(describing: $0) }), header == WorkoutEvent.headers else {
            throw SyncError.message("The workbook needs the original Steady Events tab and column headers.")
        }
        return try rows.dropFirst().filter { !$0.isEmpty }.map { try WorkoutEvent(row: $0.map { String(describing: $0) }) }
    }
    private func request(path: String, method: String, body: [String: Any]? = nil) async throws -> [String: Any] {
        guard let user = GIDSignIn.sharedInstance.currentUser else { throw SyncError.message("Reconnect Google in Settings.") }
        let refreshed = try await user.refreshTokensIfNeeded()
        guard refreshed.grantedScopes?.contains(scope) == true else { throw SyncError.message("Reconnect Google and allow access to the app’s spreadsheet.") }
        guard let url = URL(string: "https://sheets.googleapis.com/v4/spreadsheets\(path)") else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue("Bearer \(refreshed.accessToken.tokenString)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (200...299).contains(http.statusCode) else {
            let detail = (json["error"] as? [String: Any])?["message"] as? String
            throw SyncError.message(detail ?? "Google returned HTTP \(http.statusCode).")
        }
        return json
    }
}
enum SyncError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case let .message(text) = self { return text }; return nil }
}
