import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    if !ok { failures += 1; print("FAILED line \(line): \(what)") }
}

func act(_ id: String, _ sport: String, _ day: String, _ time: String?, _ minutes: Double, _ source: String, title: String? = nil, zone: String? = "Europe/Oslo") -> Activity {
    Activity(id: id, sport: sport, title: title ?? sport, day: day, time: time, zone: zone, minutes: minutes, distanceKm: nil, source: source)
}

// Categories
check(Sport.category("VirtualRide") == "Cycling", "VirtualRide")
check(Sport.category("TrailRun") == "Running", "TrailRun")
check(Sport.category("Outdoor walk") == "Walking", "Outdoor walk")
check(Sport.category("Traditional Strength Training") == "Strength", "strength")
check(Sport.category("WeightTraining") == "Strength", "WeightTraining")
check(Sport.category("Crunches") == "Crunches", "no match inside words")
check(Sport.category("RockClimbing") == "Rock Climbing", "RockClimbing")
check(Sport.category("") == "Other", "empty")

// Days and weeks
check(Day.weekStart("2027-01-01") == "2026-12-28", "week start")
check(Day.weekStart("2026-12-28") == "2026-12-28", "Monday")
check(Day.weekStart("2027-01-03") == "2026-12-28", "Sunday")
check(Day.weekNumber("2027-01-01") == 53, "week number")
check(Day.add(1, to: "2026-12-31") == "2027-01-01", "add")
check(Day.month("2027-01-31", add: -1) == "2026-12", "month back")
check(Day.grid("2027-01").count == 5 && Day.grid("2027-01")[0][0] == "2026-12-28" && Day.grid("2027-01")[4][6] == "2027-01-31", "grid January")
check(Day.grid("2026-12").last!.contains("2026-12-31"), "grid December")
check(Day.of(ISO8601DateFormatter().date(from: "2027-01-01T23:30:00Z")!, zone: TimeZone(identifier: "Europe/Oslo")!) == "2027-01-02", "local day")

// Sparky response: fields as in SparkyFitness 1.14
let json = """
{"sessions":[
 {"id":"a","type":"individual","name":"Active Calories","duration_minutes":0,"entry_date":"2026-09-07","entry_time":null,"notes":"Active calories logged from Apple Health (updated).","distance":null,"source":"HealthKit","exercise_snapshot":{"id":"x","name":"Active Calories","category":null}},
 {"id":"b","type":"individual","name":"Cycling","duration_minutes":5.790600683291753,"entry_date":"2026-04-13","entry_time":"08:27:00","notes":"Source: HealthKit, Activity Type: Cycling","distance":1.23,"source":"HealthKit","exercise_snapshot":{"id":"x","name":"Cycling","category":"Cardio"}},
 {"id":"c","type":"individual","name":"Morning trip, fast","duration_minutes":6,"entry_date":"2026-04-13","entry_time":"08:27:17","record_timezone":"Europe/Oslo","notes":"Synced from Strava. Type: Ride. Moving time: 6min. Elevation: 18m","distance":1.23,"source":"Strava","exercise_snapshot":null},
 {"id":"d","type":"preset","name":"Leg day","total_duration_minutes":45,"entry_date":"2026-04-14","notes":null,"source":"manual","status":"completed","exercises":[{"entry_time":"18:10:00"},{"entry_time":"18:00:00"}]},
 {"id":"e","type":"preset","name":"Plan","total_duration_minutes":45,"entry_date":"2026-04-15","notes":null,"source":"plan","status":"planned","exercises":[]}
],"pagination":{"page":1,"pageSize":100,"totalCount":5,"hasMore":false}}
"""
let page = try JSONDecoder().decode(SparkyPage.self, from: Data(json.utf8))
let parsed = page.activities
check(parsed.map(\.id) == ["b", "c", "d"], "entries: \(parsed.map(\.id))")
check(parsed[0].sport == "Cycling" && parsed[1].sport == "Cycling" && parsed[2].sport == "Strength", "sports")
check(parsed[1].title == "Morning trip, fast" && parsed[1].time == "08:27", "title and time")
check(parsed[2].time == "18:00", "earliest exercise")

// Nonsense from the server
func odd(_ day: String, _ minutes: String) -> Int {
    let text = #"{"sessions":[{"id":"x","type":"individual","name":"Ride","duration_minutes":"# + minutes + #","entry_date":""# + day + #""}],"pagination":{"totalCount":1,"hasMore":false}}"#
    return (try? JSONDecoder().decode(SparkyPage.self, from: Data(text.utf8)).activities.count) ?? -1
}
check(odd("2026-04-13", "20") == 1 && odd("2026-04-13T00:00:00Z", "20") == 1, "normal entry")
check(odd("2026-04-13", "1e300") == 0 && odd("2026-04-13", "-5") == 0 && odd("2026-99-99", "20") == 0 && odd("../../etc/x", "20") == 0, "nonsense dropped")

// Duplicates
setenv("TZ", "Europe/Oslo", 1)
NSTimeZone.resetSystemTimeZone()
check(Duplicates.remove(parsed).map(\.id).sorted() == ["c", "d"], "Strava wins over Apple Health")
let two = [act("1", "Cycling", "2026-04-01", "08:00", 20, "Strava"), act("2", "Cycling", "2026-04-01", "16:00", 20, "Strava")]
check(Duplicates.remove(two).count == 2, "two rides on one day")
check(Duplicates.remove(two + [act("3", "Cycling", "2026-04-01", "08:02", 19, "HealthKit"), act("4", "Cycling", "2026-04-01", "16:01", 22, "HealthKit")]).map(\.id).sorted() == ["1", "2"], "four entries, two rides")
check(Duplicates.remove([act("1", "Cycling", "2026-04-01", "08:00", 30, "Strava"), act("2", "Walking", "2026-04-01", "08:29", 30, "HealthKit")]).count == 2, "one after the other")
check(Duplicates.remove([act("1", "Cycling", "2026-04-01", nil, 30, "Strava"), act("2", "Cycling", "2026-04-01", "08:00", 31, "HealthKit")]).count == 1, "without time")
check(Duplicates.remove([act("1", "Cycling", "2026-04-01", nil, 30, "Strava"), act("2", "Cycling", "2026-04-01", nil, 30, "Strava")]).count == 2, "same source without time")
check(Duplicates.remove([act("1", "Cycling", "2026-04-01", "23:50", 40, "Strava"), act("2", "Cycling", "2026-04-02", "00:00", 30, "HealthKit")]).count == 1, "across midnight")
check(Duplicates.remove([act("1", "Cycling", "2026-04-01", "08:00", 40, Activity.manual), act("2", "Cycling", "2026-04-01", "08:00", 38, "Strava")]).map(\.id) == ["1"], "manual entry wins")

// Week
var settings = Settings()
settings.sportGoals = ["Strength": 30]
let week = [act("1", "Cycling", "2026-12-28", "08:00", 60, "Strava"), act("2", "Walking", "2026-12-30", "08:00", 15, "Strava"),
            act("3", "Cycling", "2026-12-27", "08:00", 99, "Strava")]
let sum = WeekSummary(of: "2027-01-01", activities: week, settings: settings, today: "2027-01-01")
check(sum.total == 75 && sum.left == 75 && sum.daysLeft == 3 && sum.perDay == 25, "week: \(sum)")
check(sum.rows.map(\.sport) == ["Cycling", "Walking", "Strength"] && sum.rows[2].goal == 30, "rows: \(sum.rows)")
check(sum.title(.progress) == "75/150" && sum.title(.leftDays) == "75 min · 3 d", "titles")
check(WeekSummary(of: "2026-12-27", activities: week, settings: settings, today: "2027-01-01").daysLeft == 0, "past week")
settings.weeklyGoal = 60
check(WeekSummary(of: "2027-01-01", activities: week, settings: settings, today: "2027-01-01").title(.left) == "Done", "reached")

// Crowns
func crowns(_ weeks: [(String, Double)]) -> Crowns {
    Crowns(activities: weeks.enumerated().map { act("\($0)", "Cycling", $1.0, "08:00", $1.1, "Strava") }, goal: 150, today: "2027-01-01")
}
let early = [("2026-11-02", 150.0), ("2026-11-10", 100.0), ("2026-11-15", 50.0), ("2026-11-18", 200.0)] // Three weeks, the second one in two parts.
check(crowns(early).best == 3 && crowns(early).current == 0 && crowns(early).weeks.count == 3, "old row: \(crowns(early))")
check(crowns(early + [("2026-12-21", 150), ("2026-12-30", 20)]).current == 1, "running week does not break the row")
check(crowns(early + [("2026-12-21", 150), ("2026-12-30", 150)]).current == 2, "running week counts once reached")
check(crowns([("2026-12-20", 150)]).current == 0, "last week missed")
check(crowns([("2026-12-21", 149.4)]).weeks.isEmpty && crowns([("2026-12-21", 149.6)]).best == 1, "rounded like the overview")
check(crowns([("2027-01-05", 150)]).weeks.isEmpty, "future week")
check(crowns([]) == Crowns(), "nothing")

// Merge, store
var store = Store()
store.synced = [act("old", "Cycling", "2026-01-01", "08:00", 20, "Strava"), act("gone", "Cycling", "2026-12-30", "08:00", 20, "Strava")]
store.merge([act("new", "Cycling", "2026-12-31", "08:00", 20, "Strava"), act("new", "Cycling", "2026-12-31", "08:00", 20, "Strava")], from: "2026-12-01")
check(store.synced.map(\.id) == ["old", "new"], "merge: \(store.synced.map(\.id))")
store.settings.hidden = ["Cycling"]
store.lastSync = Date(timeIntervalSince1970: 1_798_800_000)
check(store.counted().isEmpty, "hidden category")
check(try Store.decode(store.encoded()) == store, "round trip")

// Server address
check(Server.url("debian-sparky.lan/")?.absoluteString == "https://debian-sparky.lan", "server without scheme")
check(Server.url("http://debian-sparky.lan") == nil, "no plain HTTP")
check(Server.url("") == nil, "empty server")

// Versions
check(Version.isNewer("1.10", than: "1.9") && !Version.isNewer("1.9", than: "1.10") && !Version.isNewer("1.1", than: "1.1"), "versions")

// Export
let list = [act("1", "Cycling", "2027-01-01", "08:30", 60, "Strava", title: "=Ride; \"fast\""), act("2", "Walking", "2027-01-02", nil, 15, Activity.manual)]
let csv = Export.csv(list, name: { $0 }, comma: false)
check(csv.contains("2027-01-01,08:30,Cycling,\"'=Ride; \"\"fast\"\"\",60,,Strava\r\n"), csv)
check(Export.csv([Activity(id: "1", sport: "Cycling", title: "x", day: "2027-01-01", time: nil, zone: nil, minutes: 60, distanceKm: 20.5, source: "S")], name: { $0 }, comma: true).contains("2027-01-01;;Cycling;x;60;20,50;S"), "decimal comma")
let ics = Export.ics(list, name: { $0 == "Walking" ? "Spaziergang, lang" : $0 })
check(ics.contains("DTSTART:20270101T073000Z\r\nDTEND:20270101T083000Z\r\n"), ics)
check(ics.contains("DTSTART;VALUE=DATE:20270102\r\nDTEND;VALUE=DATE:20270103\r\n"), "all day")
check(ics.contains("SUMMARY:Spaziergang\\, lang (15 min)\r\n"), "escaped")
check(!Export.ics([act("x\r\nATTACH:evil", "Cycling", "2027-01-01", nil, 5, "S")], name: { $0 }).contains("\r\nATTACH"), "no foreign calendar lines")
check(Export.fold(String(repeating: "ä", count: 100)).components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 }, "fold")

// Backups
let files = (1...31).map { Backup.file(String(format: "2026-12-%02d", $0)) } + ["SportMinutes-notes.json", "other.txt"]
check(Backup.outdated(files) == ["SportMinutes-2026-12-01.json"], "outdated: \(Backup.outdated(files))")

// Sync with a small stand-in for Sparky (tests/server.py)
let server = URL(string: "http://127.0.0.1:8799")!
do {
    let all = try await Sparky.fetch(server: server, key: "right", from: nil)
    check(all.count == 250, "all pages: \(all.count)")
    let recent = try await Sparky.fetch(server: server, key: "right", from: "2026-12-20")
    check(recent.count == 100, "stops at the cutoff: \(recent.count)")
} catch { check(false, "sync: \(error)") }
do {
    _ = try await Sparky.fetch(server: server, key: "wrong", from: nil)
    check(false, "wrong key accepted")
} catch { check(error.localizedDescription == "Sparky rejected the API key", "\(error)") }
do {
    _ = try await Sparky.fetch(server: server.appendingPathComponent("moved"), key: "right", from: nil)
    check(false, "redirect followed")
} catch { check(error.localizedDescription.contains("302"), "\(error)") }

// Saving, damaged file, restore
let files2 = Files(folder: FileManager.default.temporaryDirectory.appendingPathComponent("sportminutes-\(UUID().uuidString)"))
let second = files2.folder.appendingPathComponent("second")
try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
await MainActor.run {
    let model = Model(files: files2)
    model.launch()
    model.put(act("m", "Yoga", "2026-12-30", "08:00", 25, Activity.manual))
    model.change { $0.weeklyGoal = 200; $0.backupFolder = second.path }
    model.backUp(force: true)
    check(model.backupError.isEmpty && files2.list(files2.backups).count == 1 && files2.list(second).count == 1, "backup in both folders: \(model.backupError)")

    let again = Model(files: files2)
    again.launch()
    check(again.store == model.store, "loaded again")

    try! Data("broken".utf8).write(to: files2.data)
    let repaired = Model(files: files2)
    repaired.launch()
    check(repaired.store.manual.count == 1 && repaired.store.settings.weeklyGoal == 200 && !repaired.notice.isEmpty, "repaired from the backup")

    repaired.delete(repaired.store.manual[0])
    repaired.restore(files2.list(second)[0].url)
    check(repaired.store.manual.count == 1, "restored")

    repaired.change { $0.backupFolder = "/Volumes/missing" }
    repaired.backUp(force: true)
    check(repaired.backupError.contains("not available") && !FileManager.default.fileExists(atPath: "/Volumes/missing"), "missing volume")
}

print(failures == 0 ? "All tests passed." : "\(failures) test(s) failed.")
exit(failures == 0 ? 0 : 1)
