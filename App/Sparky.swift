import Foundation
import Security

struct AppError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// Redirects are not followed, so the API key only ever goes to the chosen server.
/// An untrusted certificate is accepted only for that server, and only if the user allowed it.
private final class Guardian: NSObject, URLSessionTaskDelegate {
    let host: String?

    init(untrusted host: String?) { self.host = host }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust, let host = host,
              space.host.caseInsensitiveCompare(host) == .orderedSame, let trust = space.serverTrust else {
            return completionHandler(.performDefaultHandling, nil)
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}

/// Reads workouts from SparkyFitness. Never writes.
enum Sparky {
    private static func session(_ untrusted: String?) -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.httpCookieStorage = nil
        return URLSession(configuration: c, delegate: Guardian(untrusted: untrusted), delegateQueue: nil)
    }

    private static func page(_ number: Int, session: URLSession, server: URL, key: String) async throws -> SparkyPage {
        var parts = URLComponents(url: server.appendingPathComponent("api/v2/exercise-entries/history"), resolvingAgainstBaseURL: false)!
        parts.queryItems = [URLQueryItem(name: "page", value: "\(number)"), URLQueryItem(name: "pageSize", value: "100")]
        var request = URLRequest(url: parts.url!)
        request.setValue(key, forHTTPHeaderField: "X-API-Key")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: break
        case 401, 403: throw AppError("Sparky rejected the API key")
        case 429: throw AppError("Sparky is busy, next try later")
        case let code: throw AppError("Sparky answered with error \(code)")
        }
        do { return try JSONDecoder().decode(SparkyPage.self, from: data) } catch { throw AppError("This server did not answer like SparkyFitness") }
    }

    /// Workouts from the newest back to `cutoff`, or all of them. Sparky sorts by date, newest first.
    static func fetch(server: URL, key: String, allowUntrusted: Bool = false, from cutoff: String?) async throws -> [Activity] {
        let session = session(allowUntrusted ? server.host : nil)
        defer { session.finishTasksAndInvalidate() }
        var list: [Activity] = [], number = 1
        while true {
            let p = try await page(number, session: session, server: server, key: key)
            if number == 1 && p.pagination.totalCount == 0 { throw AppError("Sparky has no entries") }
            list += p.activities
            if !p.pagination.hasMore || p.sessions.isEmpty { return list }
            if let cutoff = cutoff, let oldest = p.sessions.compactMap(\.entry_date).min(), oldest < cutoff { return list }
            number += 1
            if number > 500 { throw AppError("Sparky sent too many pages") }
        }
    }
}

/// The API key lives in the macOS keychain, not in the data file or the backups.
enum KeyStore {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                               kSecAttrService as String: "SportMinutes", kSecAttrAccount as String: "sparky-api-key"]

    static func read() -> String? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &result)
        return status == errSecSuccess ? (result as? Data).flatMap { String(data: $0, encoding: .utf8) } : nil
    }

    static func write(_ key: String) throws {
        // Delete first: an updated app may not be allowed to change the old item.
        SecItemDelete(query as CFDictionary)
        if key.isEmpty { return }
        let status = SecItemAdd(query.merging([kSecValueData as String: Data(key.utf8)]) { $1 } as CFDictionary, nil)
        if status != errSecSuccess { throw AppError("The keychain refused the API key (\(status))") }
    }
}
