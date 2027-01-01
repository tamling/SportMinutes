
// Runs inside an app bundle, because only there macOS applies the network rules of Info.plist.
func attempt(_ server: String, _ allow: Bool) async -> String {
    do { return "\(try await Sparky.fetch(server: URL(string: server)!, key: "right", allowUntrusted: allow, from: nil).count)" } catch {
        return (error as? URLError).map { "\($0.code.rawValue)" } ?? "\(error)"
    }
}
let server = "https://sparky.lan:8798"
// The very first check of an unknown certificate can take longer than the timeout on a fresh Mac.
var before = ""
for _ in 1...4 { before = await attempt(server, false); if before != "-1001" { break } }
let allowed = await attempt(server, true), after = await attempt(server, false)
print("Untrusted certificate: refused \(before), accepted \(allowed), refused again \(after)")
exit(before == "-1202" && allowed == "250" && after == "-1202" ? 0 : 1)
