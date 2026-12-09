import Foundation
import Observation
import WidgetKit

@Observable @MainActor
final class AppSession {
    private let api: ParsonageAPI
    private var token: String?
    private(set) var account: Account?
    private(set) var challenge: String?
    private(set) var restoring = true
    private(set) var working = false
    var calendarRevision = 0
    var error: String?

    init(api: ParsonageAPI = ParsonageAPI()) {
        self.api = api
    }

    func restore() async {
        guard restoring else { return }
        defer { restoring = false }
        do {
            guard let saved = try SessionKeychain.load() else { return }
            account = try await api.account(token: saved)
            token = saved
            // A sign-in saved before the Today widget existed moves into the
            // app group, so the widget can read it.
            if (try? SessionKeychain.loadShared()) != saved {
                try? SessionKeychain.save(saved)
                WidgetCenter.shared.reloadAllTimelines()
            }
        } catch let failure as APIError where failure.sessionExpired {
            clearSession()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func signIn(email: String, password: String) async {
        await authenticate { try await api.signIn(email: email, password: password) }
    }

    func verify(code: String, usingRecoveryCode: Bool) async {
        guard let challenge else { return }
        await authenticate {
            try await api.verify(challenge: challenge, code: code, recovery: usingRecoveryCode)
        }
    }

    func restartSignIn() {
        challenge = nil
        error = nil
    }

    func loadWeek(household: Household, start: String?, days: Int = 7) async throws -> FamilyWeek {
        guard let token else { throw APIError.rejected(401, nil, "Please sign in again.") }
        do {
            return try await api.week(token: token, household: household.id, start: start, days: days)
        } catch let failure as APIError where failure.sessionExpired {
            clearSession()
            error = "Your sign-in expired. Please sign in again."
            throw failure
        }
    }

    func resource<T: Decodable & Sendable>(_ path: String, household: Household, method: String = "GET", fields: [String: String]? = nil, query: [URLQueryItem] = [], body: Data? = nil) async throws -> T {
        guard let token else { throw APIError.rejected(401, nil, "Please sign in again.") }
        do {
            return try await api.request(path, method: method, token: token, household: household.id, query: query, fields: fields, body: body)
        } catch let failure as APIError where failure.sessionExpired {
            clearSession()
            error = "Please sign in again."
            throw failure
        }
    }

    func upload<T: Decodable & Sendable>(_ path: String, household: Household, fields: [String: String], files: [(field: String, data: Data)]) async throws -> T {
        guard let token else { throw APIError.rejected(401, nil, "Please sign in again.") }
        do {
            return try await api.upload(path, token: token, household: household.id, fields: fields, files: files)
        } catch let failure as APIError where failure.sessionExpired {
            clearSession()
            error = "Please sign in again."
            throw failure
        }
    }

    func signOut() async {
        guard !working else { return }
        working = true
        defer { working = false }

        let saved = token
        guard clearSession() else { return }
        if let saved {
            try? await api.signOut(token: saved)
        }
    }

    private func authenticate(_ action: () async throws -> SignInResponse) async {
        guard !working else { return }
        working = true
        error = nil
        defer { working = false }
        do {
            let response = try await action()
            if let challenge = response.challenge {
                self.challenge = challenge
                return
            }
            guard let token = response.token, let account = response.user else {
                throw APIError.invalidResponse
            }
            try SessionKeychain.save(token)
            self.token = token
            self.account = account
            challenge = nil
            WidgetCenter.shared.reloadAllTimelines()
        } catch let failure as APIError where failure.challengeExpired {
            restartSignIn()
            error = failure.localizedDescription
        } catch {
            self.error = error.localizedDescription
        }
    }

    @discardableResult
    private func clearSession() -> Bool {
        do {
            try SessionKeychain.clear()
            SharedStore.clear()
            WidgetCenter.shared.reloadAllTimelines()
            token = nil
            account = nil
            challenge = nil
            error = nil
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
}
