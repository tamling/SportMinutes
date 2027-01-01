import Foundation

/// Finds new releases on GitHub and installs them with the installer of the release.
enum Updater {
    private static let api = URL(string: "https://api.github.com/repos/tamling/SportMinutes/releases/latest")!
    private static let installer = URL(string: "https://github.com/tamling/SportMinutes/releases/latest/download/install.sh")!

    static var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    private static func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("SportMinutes", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw AppError("GitHub did not answer, try again later") }
        return data
    }

    /// The version of the newest release.
    static func latest() async throws -> String {
        struct Release: Decodable { let tag_name: String }
        let tag = try JSONDecoder().decode(Release.self, from: await get(api)).tag_name
        return tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
    }

    /// Builds and installs the newest release. On success the installer ends this app and starts the new one,
    /// so this only returns when something went wrong. The output goes to a file because a pipe would break then.
    static func install(log: URL) async throws {
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("SportMinutes-install-\(UUID().uuidString).sh")
        try await get(installer).write(to: script)
        defer { try? FileManager.default.removeItem(at: script) }
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: log)
        let output = try FileHandle(forWritingTo: log), process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = output
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            process.terminationHandler = { _ in done.resume() }
            do { try process.run() } catch { process.terminationHandler = nil; done.resume() }
        }
        if process.processIdentifier != 0, !process.isRunning, process.terminationStatus == 0 {
            throw AppError("Installed. Quit SportMinutes and open it again.")
        }
        let last = (try? String(contentsOf: log, encoding: .utf8))?.split(separator: "\n").last.map(String.init) ?? "The installer did not start"
        throw AppError("Update failed. \(last)")
    }
}
