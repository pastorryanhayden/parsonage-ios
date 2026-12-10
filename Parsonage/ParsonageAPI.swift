import Foundation

struct ParsonageAPI {
    private let baseURL = Self.defaultBaseURL

    /// Production, except that a debug build run with PARSONAGE_API_URL set
    /// (e.g. http://127.0.0.1:8000/api/ against `php artisan serve`) talks to
    /// that server instead. Release builds always use production.
    private static var defaultBaseURL: URL {
        #if DEBUG
        if let override = ProcessInfo.processInfo.environment["PARSONAGE_API_URL"], let url = URL(string: override) {
            return url
        }
        #endif
        return URL(string: "https://parsonage.haydenindustries.com/api/")!
    }
    let session: URLSession

    init(session: URLSession = URLSession(configuration: .ephemeral)) {
        self.session = session
    }

    func signIn(email: String, password: String) async throws -> SignInResponse {
        try await request("auth/login", method: "POST", fields: [
            "email": email, "password": password, "device_name": "Parsonage for iPhone"
        ])
    }

    func verify(challenge: String, code: String, recovery: Bool) async throws -> SignInResponse {
        try await request("auth/two-factor", method: "POST", fields: [
            "challenge": challenge, recovery ? "recovery_code" : "code": code
        ])
    }

    func account(token: String) async throws -> Account {
        try await request("me", token: token)
    }

    func week(token: String, household: Int, start: String?, days: Int) async throws -> FamilyWeek {
        try await request("week", token: token, household: household, query: [URLQueryItem(name: "days", value: String(days))] + (start.map {
            [URLQueryItem(name: "start", value: $0)]
        } ?? []))
    }

    func signOut(token: String) async throws {
        let _: EmptyResponse = try await request("auth/logout", method: "POST", token: token)
    }

    func request<Response: Decodable>(
        _ path: String,
        method: String = "GET",
        token: String? = nil,
        household: Int? = nil,
        query: [URLQueryItem] = [],
        fields: [String: String]? = nil,
        body: Data? = nil
    ) async throws -> Response {
        let endpoint = URL(string: path, relativeTo: baseURL)!
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: true)!
        if !query.isEmpty { components.queryItems = query }

        var request = URLRequest(url: components.url!, timeoutInterval: 20)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let household { request.setValue(String(household), forHTTPHeaderField: "X-Household-Id") }
        if fields != nil || body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try body ?? JSONEncoder().encode(fields)
        }

        return try await send(request)
    }

    /// A multipart/form-data request, for photos. Each file goes up under the
    /// field name given (like "photos[]") as a JPEG.
    func upload<Response: Decodable>(
        _ path: String,
        token: String,
        household: Int,
        fields: [String: String],
        files: [(field: String, data: Data)]
    ) async throws -> Response {
        let boundary = "Parsonage-\(UUID().uuidString)"
        var body = Data()
        func line(_ text: String) { body.append(Data((text + "\r\n").utf8)) }
        for (name, value) in fields.sorted(by: { $0.key < $1.key }) {
            line("--\(boundary)")
            line("Content-Disposition: form-data; name=\"\(name)\"")
            line("")
            line(value)
        }
        for (index, file) in files.enumerated() {
            line("--\(boundary)")
            line("Content-Disposition: form-data; name=\"\(file.field)\"; filename=\"photo-\(index + 1).jpg\"")
            line("Content-Type: image/jpeg")
            line("")
            body.append(file.data)
            line("")
        }
        line("--\(boundary)--")

        var request = URLRequest(url: URL(string: path, relativeTo: baseURL)!, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(String(household), forHTTPHeaderField: "X-Household-Id")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try await send(request)
    }

    private func send<Response: Decodable>(_ request: URLRequest) async throws -> Response {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let failure = try? JSONDecoder().decode(ServerFailure.self, from: data)
            let field = failure?.errors?.keys.sorted().first
            let message = field.flatMap { failure?.errors?[$0]?.first } ?? failure?.message
            throw APIError.rejected(http.statusCode, field, message)
        }

        if data.isEmpty, let empty = EmptyResponse() as? Response { return empty }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(Response.self, from: data)
        } catch {
            throw APIError.invalidResponse
        }
    }

    struct EmptyResponse: Decodable {}
    private struct ServerFailure: Decodable {
        let message: String?
        let errors: [String: [String]]?
    }
}

enum APIError: LocalizedError {
    case invalidResponse
    case rejected(Int, String?, String?)

    var errorDescription: String? {
        switch self {
        case .invalidResponse: "Parsonage returned an unexpected response."
        case .rejected(let status, _, let message):
            status >= 500 ? "Parsonage is temporarily unavailable." : (message ?? "The request couldn’t be completed.")
        }
    }

    var sessionExpired: Bool {
        if case .rejected(401, _, _) = self { return true }
        return false
    }

    var challengeExpired: Bool {
        if case .rejected(_, "challenge", _) = self { return true }
        return false
    }
}
