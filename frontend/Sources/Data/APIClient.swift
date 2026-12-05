import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import DayCore

struct AppError: LocalizedError, Sendable { var message: String; var errorDescription: String? { message } }

final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
}

enum SyncTransportError: Error { case historyChanged }

struct DayOSHTTPError: LocalizedError {
    let status: Int
    var reason: String? = nil
    var errorDescription: String? { reason ?? "Server rejected request (\(status))" }

    /// Server error envelope `{"error": "..."}`; untrusted, so bounded and single-line.
    static func reason(from body: Data) -> String? {
        struct Envelope: Decodable { let error: String }
        guard body.count <= 4096, let text = try? JSONDecoder().decode(Envelope.self, from: body).error else { return nil }
        let line = text.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return line.isEmpty ? nil : String(line.prefix(300))
    }
}

struct TickStatus: Decodable, Sendable { var enabled: Bool; var running: Bool; var lastSuccess: String; var message: String; var publishEnabled: Bool? }

struct TickPublishProject: Decodable, Identifiable, Sendable {
    let id: String
    let name: String
}

enum TickPublishStatus: String, Decodable, Sendable {
    case published, uncertain, denied
}

struct MacWorker: Decodable, Sendable, Identifiable {
    let id: String
    let seen: String
    let capability: String
    let busy: Bool
}
struct MacCommand: Encodable, Sendable {
    let action: String
    var id: String? = nil
    var worker: String? = nil
    var attempt: String? = nil
    var capability: String? = nil
    var busy: Bool? = nil
    var error: String? = nil
    var records: [Record]? = nil
}
struct MacResponse: Decodable, Sendable {
    let record: Record?
    let workers: [MacWorker]
}
struct APIClient: Sendable {
    let endpoint: URL
    let token: String
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 8; c.timeoutIntervalForResource = 20
        c.httpShouldSetCookies = false; c.urlCache = nil
        return URLSession(configuration: c, delegate: NoRedirect(), delegateQueue: nil)
    }()
    static func validatedURL(_ text: String) throws -> URL {
        guard let c = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), c.scheme == "https", c.host != nil, c.user == nil, c.password == nil, c.query == nil, c.fragment == nil, c.path.isEmpty || c.path == "/", let url = c.url else {
            throw AppError(message: "Enter an HTTPS server origin, for example https://192.0.2.10:8000")
        }
        return url
    }
    private func request<T: Decodable & Sendable>(_ path: String, body: Data? = nil, history: String? = nil) async throws -> T {
        guard let url = URL(string: path, relativeTo: endpoint)?.absoluteURL else { throw AppError(message: "Invalid server URL") }
        var r = URLRequest(url: url); r.httpMethod = body == nil ? "GET" : "POST"; r.httpBody = body
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let history { r.setValue(history, forHTTPHeaderField: "DayOS-History") }
        if body != nil { r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        #if canImport(FoundationNetworking)
        let (data, response) = try await Self.session.data(for: r)
        guard data.count <= 4_000_000 else { throw AppError(message: "Server response exceeded safe size.") }
        #else
        let (bytes, response) = try await Self.session.bytes(for: r)
        #endif
        if (response as? HTTPURLResponse)?.statusCode == 412 { throw SyncTransportError.historyChanged }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            #if canImport(FoundationNetworking)
            let head = Data(data.prefix(4096))
            #else
            var head = Data()
            // A failed body read must not hide the HTTP status the outbox relies on.
            do { for try await byte in bytes { guard head.count < 4097 else { break }; head.append(byte) } } catch {}
            #endif
            throw DayOSHTTPError(status: (response as? HTTPURLResponse)?.statusCode ?? 0, reason: DayOSHTTPError.reason(from: head))
        }
        #if !canImport(FoundationNetworking)
        var data = Data()
        for try await byte in bytes {
            guard data.count < 4_000_000 else { throw AppError(message: "Server response exceeded safe size.") }
            data.append(byte)
        }
        #endif
        return try JSONDecoder().decode(T.self, from: data)
    }
    func macAnalysis(_ command: MacCommand, history: String) async throws -> MacResponse {
        try await request("/api/mac-analysis", body: JSONEncoder().encode(command), history: history)
    }
    func tickRefresh() async throws -> TickStatus { try await request("/api/ticktick/refresh", body: Data("{}".utf8)) }
    func tickStatus() async throws -> TickStatus { try await request("/api/ticktick/status") }
    func tickPublishProjects() async throws -> [TickPublishProject] {
        try await request("/api/ticktick/publish/projects")
    }

    func publishTickCopy(_ record: Record, project: String, history: String) async throws -> TickPublishStatus {
        struct Copy: Encodable { let id: String; let revision: Int64; let project: String }
        struct Result: Decodable, Sendable { let status: TickPublishStatus }
        let body = try JSONEncoder().encode(Copy(id: record.id, revision: record.revision, project: project))
        let result: Result = try await request("/api/ticktick/publish", body: body, history: history)
        return result.status
    }

    func changes(after cursor: Int64, history: String? = nil) async throws -> Page {
        let page: Page = try await request("/api/sync/changes?after=\(cursor)", history: history)
        guard let proof = page.history, !proof.isEmpty else {
            throw AppError(message: "Update the DayOS server to enable restore-safe synchronization.")
        }
        return page
    }
    func send(_ mutation: Mutation, history: String) async throws -> SyncResult {
        try await syncWrite("/api/sync/mutations", body: JSONEncoder().encode(mutation), history: history)
    }
    func resolve(_ resolution: Resolution, history: String) async throws -> SyncResult {
        try await syncWrite("/api/sync/conflicts/resolve", body: JSONEncoder().encode(resolution), history: history)
    }
    func purge(id: String, expected: Int64, history: String, before: String? = nil, completed: Bool = false) async throws -> SyncResult {
        struct Purge: Encodable { let id: String; let expected: Int64; let before: String?; let completed: Bool }
        return try await syncWrite("/api/sync/purge", body: JSONEncoder().encode(Purge(id: id, expected: expected, before: before, completed: completed)), history: history)
    }
    func compact(history: String) async throws {
        struct Reply: Decodable, Sendable { let history: String }
        let _: Reply = try await request("/api/sync/compact", body: Data("{\"confirm\":true}".utf8), history: history)
    }

    private func syncWrite(_ path: String, body: Data, history: String) async throws -> SyncResult {
        let result: SyncResult = try await request(path, body: body, history: history)
        guard let proof = result.history, !proof.isEmpty,
              result.record != nil || result.conflict != nil else {
            throw AppError(message: "The server did not confirm the write. Your local version is preserved.")
        }
        return result
    }
}
