
// Runs inside an app bundle, because only there macOS applies the network rules of Info.plist.
func attempt(_ server: String, _ allow: Bool) async -> String {
    do { return "\(try await Sparky.fetch(server: URL(string: server)!, key: "right", allowUntrusted: allow, from: nil).count)" } catch {
        return (error as? URLError).map { "\($0.code.rawValue)" } ?? "\(error)"
    }
}
let strict = await attempt("https://sparky.lan:8798", false), allowed = await attempt("https://sparky.lan:8798", true)
print("Untrusted certificate refused: \(strict), accepted: \(allowed)")
exit(["-1202", "-1200"].contains(strict) && allowed == "250" ? 0 : 1)
