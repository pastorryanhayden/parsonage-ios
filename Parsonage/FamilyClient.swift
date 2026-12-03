import SwiftUI

struct FamilyClient {
    let session: AppSession
    let household: Household

    func get<T: Decodable & Sendable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        try await session.resource(path, household: household, query: query)
    }

    func save(_ path: String, _ method: String, _ fields: [String: String] = [:]) async throws {
        let _: ParsonageAPI.EmptyResponse = try await session.resource(path, household: household, method: method, fields: fields)
    }
}

struct Loaded<Value, Content: View>: View {
    let load: () async throws -> Value
    @ViewBuilder let content: (Value) -> Content
    @State private var value: Value?
    @State private var error: String?

    var body: some View {
        Group {
            if let error {
                ContentUnavailableView { Label("Couldn’t load this section", systemImage: "wifi.exclamationmark") } description: { Text(error) } actions: { Button("Try again") { Task { await refresh() } } }
            } else if let value {
                content(value).refreshable { await refresh() }
            } else {
                ProgressView()
            }
        }
        .task { await refresh() }
    }

    private func refresh() async {
        do {
            let result = try await load()
            try Task.checkCancellation()
            value = result
            error = nil
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}

struct NamedRow: Decodable, Identifiable, Hashable {
    let id: Int
    let name: String
}

struct WebSettingsLink: View {
    let title: String
    let path: String
    var body: some View {
        Link(destination: URL(string: "https://parsonage.haydenindustries.com/app/" + path)!) {
            Label(title, systemImage: "safari")
        }
    }
}

struct SaveButton: View {
    let title: String
    let action: () async throws -> Void
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        Button(title) {
            guard !busy else { return }
            busy = true
            Task {
                defer { busy = false }
                do { try await action() } catch { self.error = error.localizedDescription }
            }
        }
        .disabled(busy)
        .alert("Couldn’t complete that change", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") {}
        } message: { Text(error ?? "") }
    }
}
