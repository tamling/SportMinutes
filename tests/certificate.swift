
// Runs inside an app bundle, because only there macOS applies the network rules of Info.plist.
func attempt(_ server: String, _ allow: Bool) async -> String {
    do { return "\(try await Sparky.fetch(server: URL(string: server)!, key: "right", allowUntrusted: allow, from: nil).count)" } catch {
        return (error as? URLError).map { "\($0.code.rawValue)" } ?? "\(error)"
    }
}
for (server, allow) in [("https://sparky.lan:8798", false), ("https://sparky.lan:8798", false), ("https://sparky.lan:8798", true), ("https://sparky.lan:8798", false), ("https://api.github.com", false), ("https://api.github.com", true)] {
    let start = Date()
    print("DIAG", server, allow, await attempt(server, allow), Date().timeIntervalSince(start))
}
exit(1)
