import Foundation

/// One workout, either synced from SparkyFitness or entered by hand.
struct Activity: Codable, Identifiable, Equatable {
    var id: String
    var sport: String
    var title: String
    /// Local day, yyyy-MM-dd.
    var day: String
    /// Local start time, HH:mm. Missing when Sparky has none.
    var time: String?
    /// IANA time zone of the start time. Missing means the zone of this Mac.
    var zone: String?
    var minutes: Double
    var distanceKm: Double?
    var source: String

    static let manual = "Manual"
    var isManual: Bool { source == Activity.manual }

    var start: Date? {
        guard let time = time else { return nil }
        let d = day.split(separator: "-").compactMap { Int($0) }, t = time.split(separator: ":").compactMap { Int($0) }
        guard d.count == 3, t.count >= 2 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone.flatMap { TimeZone(identifier: $0) } ?? .current
        return calendar.date(from: DateComponents(year: d[0], month: d[1], day: d[2], hour: t[0], minute: t[1]))
    }
}

struct Settings: Codable, Equatable {
    enum Title: String, Codable, CaseIterable { case progress, left, leftDays, icon }

    var weeklyGoal = 150
    var sportGoals: [String: Int] = [:]
    var names: [String: String] = [:]
    var hidden: Set<String> = []
    var title = Title.progress
    var server = ""
    /// Accept a certificate this Mac does not trust. Only for the server above.
    var allowUntrusted = false
    var backupFolder: String?

    init() {}

    /// Missing fields keep their defaults, so files from other versions stay readable.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weeklyGoal = try c.decodeIfPresent(Int.self, forKey: .weeklyGoal) ?? weeklyGoal
        sportGoals = try c.decodeIfPresent([String: Int].self, forKey: .sportGoals) ?? sportGoals
        names = try c.decodeIfPresent([String: String].self, forKey: .names) ?? names
        hidden = try c.decodeIfPresent(Set<String>.self, forKey: .hidden) ?? hidden
        title = (try? c.decodeIfPresent(Title.self, forKey: .title)) ?? title
        server = try c.decodeIfPresent(String.self, forKey: .server) ?? server
        allowUntrusted = try c.decodeIfPresent(Bool.self, forKey: .allowUntrusted) ?? allowUntrusted
        backupFolder = try c.decodeIfPresent(String.self, forKey: .backupFolder)
    }
}

struct Store: Codable, Equatable {
    var version = 1
    var settings = Settings()
    var synced: [Activity] = []
    var manual: [Activity] = []
    var lastSync: Date?
    var lastFullSync: Date?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        settings = try c.decodeIfPresent(Settings.self, forKey: .settings) ?? settings
        synced = try c.decodeIfPresent([Activity].self, forKey: .synced) ?? synced
        manual = try c.decodeIfPresent([Activity].self, forKey: .manual) ?? manual
        lastSync = try c.decodeIfPresent(Date.self, forKey: .lastSync)
        lastFullSync = try c.decodeIfPresent(Date.self, forKey: .lastFullSync)
    }

    static func decode(_ data: Data) throws -> Store {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Store.self, from: data)
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// Every activity once, without hidden categories, oldest first.
    func counted() -> [Activity] {
        Duplicates.remove(manual + synced).filter { !settings.hidden.contains($0.sport) }
            .sorted { ($0.day, $0.time ?? "") < ($1.day, $1.time ?? "") }
    }

    func name(_ sport: String) -> String {
        let name = settings.names[sport]?.trimmingCharacters(in: .whitespaces) ?? ""
        return name.isEmpty ? sport : name
    }

    /// Replaces the synced activities from `cutoff` on. Older ones stay, even if they are gone on the server.
    mutating func merge(_ fetched: [Activity], from cutoff: String?) {
        let old = cutoff.map { day in synced.filter { $0.day < day } } ?? []
        var seen = Set<String>()
        synced = (old + fetched.filter { a in cutoff.map { a.day >= $0 } ?? true }).filter { seen.insert($0.id).inserted }
    }
}

enum Sport {
    static let all = ["Cycling", "Running", "Walking", "Hiking", "Swimming", "Strength", "Yoga", "Rowing", "Skiing", "Other"]

    private static let words: [(sport: String, words: Set<String>)] = [
        ("Cycling", ["ride", "cycling", "cycle", "bike", "biking", "velomobile", "handcycle", "zwift"]),
        ("Running", ["run", "running", "treadmill", "jog", "jogging"]),
        ("Hiking", ["hike", "hiking"]),
        ("Walking", ["walk", "walking"]),
        ("Swimming", ["swim", "swimming"]),
        ("Strength", ["strength", "weight", "weights", "crossfit", "core"]),
        ("Yoga", ["yoga", "pilates", "flexibility", "stretching", "barre"]),
        ("Rowing", ["row", "rowing"]),
        ("Skiing", ["ski", "skiing", "snowboard", "snowboarding"]),
        ("Other", ["workout", "other", "cardio", "session"])
    ]

    /// "MountainBikeRide" -> ["Mountain", "Bike", "Ride"]
    static func split(_ raw: String) -> [String] {
        var parts: [String] = [], word = ""
        var lastLower = false
        for c in raw {
            if !c.isLetter || (c.isUppercase && lastLower) {
                if !word.isEmpty { parts.append(word) }
                word = ""
            }
            if c.isLetter { word.append(c) }
            lastLower = c.isLowercase
        }
        if !word.isEmpty { parts.append(word) }
        return parts
    }

    static func category(_ raw: String) -> String {
        let parts = split(raw), lower = Set(parts.map { $0.lowercased() })
        if let hit = words.first(where: { !$0.words.isDisjoint(with: lower) }) { return hit.sport }
        return parts.isEmpty ? "Other" : parts.joined(separator: " ")
    }
}

/// The same workout often arrives twice: from Strava and from Apple Health.
enum Duplicates {
    private static func rank(_ a: Activity) -> Int {
        if a.isManual { return 0 }
        return a.source.lowercased() == "strava" ? 1 : 2
    }

    static func same(_ a: Activity, _ b: Activity) -> Bool {
        if let s = a.start, let t = b.start {
            let overlap = min(s.addingTimeInterval(a.minutes * 60), t.addingTimeInterval(b.minutes * 60)).timeIntervalSince(max(s, t))
            return overlap >= min(a.minutes, b.minutes) * 30 // At least half of the shorter one.
        }
        // Without a time: same day, same sport, nearly the same length, but never within one source.
        return a.day == b.day && a.source != b.source && a.sport == b.sport
            && abs(a.minutes - b.minutes) <= max(a.minutes, b.minutes) * 0.1
    }

    static func remove(_ list: [Activity]) -> [Activity] {
        // By the start in absolute time, a workout can only match one on the same day or the day next to it.
        var kept: [String: [Activity]] = [:]
        for a in list.sorted(by: { (rank($0), -$0.minutes, $0.id) < (rank($1), -$1.minutes, $1.id) }) {
            let days = [a.day, Day.add(-1, to: a.day), Day.add(1, to: a.day)]
            if days.contains(where: { kept[$0]?.contains { same($0, a) } ?? false }) { continue }
            kept[a.day, default: []].append(a)
        }
        return kept.values.flatMap { $0 }
    }
}

/// Calendar days as yyyy-MM-dd. Weeks start on Monday.
enum Day {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .iso8601)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    static func of(_ date: Date, zone: TimeZone = .current) -> String {
        var c = calendar
        c.timeZone = zone
        let p = c.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!)
    }

    static func utc(_ day: String) -> Date {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return Date(timeIntervalSince1970: 0) }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) ?? Date(timeIntervalSince1970: 0)
    }

    static func isValid(_ day: String) -> Bool { of(utc(day), zone: calendar.timeZone) == day }

    static func add(_ days: Int, to day: String) -> String {
        of(calendar.date(byAdding: .day, value: days, to: utc(day))!, zone: calendar.timeZone)
    }

    static func weekStart(_ day: String) -> String {
        add(-((calendar.component(.weekday, from: utc(day)) + 5) % 7), to: day)
    }

    static func week(_ day: String) -> [String] {
        let start = weekStart(day)
        return (0..<7).map { add($0, to: start) }
    }

    static func weekNumber(_ day: String) -> Int { calendar.component(.weekOfYear, from: utc(day)) }

    /// yyyy-MM, moved by a number of months.
    static func month(_ day: String, add months: Int = 0) -> String {
        let first = utc(String(day.prefix(7)) + "-01")
        return String(of(calendar.date(byAdding: .month, value: months, to: first)!, zone: calendar.timeZone).prefix(7))
    }

    /// Whole weeks that cover a month.
    static func grid(_ month: String) -> [[String]] {
        var start = weekStart(month + "-01"), rows: [[String]] = []
        while start.prefix(7) <= month.prefix(7) {
            rows.append(week(start))
            start = add(7, to: start)
        }
        return rows
    }
}

struct WeekSummary: Equatable {
    struct Row: Equatable, Identifiable {
        let sport: String
        let minutes: Int
        let goal: Int?
        var id: String { sport }
    }

    let days: [String]
    let goal: Int
    let total: Int
    let rows: [Row]
    /// Days left in the week, today included. Zero for past weeks.
    let daysLeft: Int

    var left: Int { max(0, goal - total) }
    var fraction: Double { goal > 0 ? min(1, Double(total) / Double(goal)) : 0 }
    var perDay: Int { daysLeft > 0 ? Int((Double(left) / Double(daysLeft)).rounded(.up)) : 0 }

    init(of day: String, activities: [Activity], settings: Settings, today: String) {
        let span = Day.week(day)
        days = span
        goal = settings.weeklyGoal
        let week = activities.filter { $0.day >= span[0] && $0.day <= span[6] }
        total = Int(week.reduce(0) { $0 + $1.minutes }.rounded())
        var sums: [String: Double] = [:]
        week.forEach { sums[$0.sport, default: 0] += $0.minutes }
        for (sport, goal) in settings.sportGoals where goal > 0 && !settings.hidden.contains(sport) { sums[sport, default: 0] += 0 }
        rows = sums.map { Row(sport: $0.key, minutes: Int($0.value.rounded()), goal: settings.sportGoals[$0.key].flatMap { $0 > 0 ? $0 : nil }) }
            .sorted { ($1.minutes, $0.sport) < ($0.minutes, $1.sport) }
        daysLeft = today > span[6] ? 0 : span.filter { $0 >= today }.count
    }

    func title(_ style: Settings.Title) -> String {
        switch style {
        case .progress: return "\(total)/\(goal)"
        case .left: return left == 0 ? "Done" : "\(left) min"
        case .leftDays: return left == 0 ? "Done" : "\(left) min · \(daysLeft) d"
        case .icon: return ""
        }
    }
}

/// The weeks in which the goal was reached, measured against the current goal.
struct Crowns: Equatable {
    /// The Mondays of these weeks.
    private(set) var weeks: Set<String> = []
    /// Weeks in a row up to now. The running week counts once it is reached and breaks nothing before.
    private(set) var current = 0
    private(set) var best = 0

    init() {}

    init(activities: [Activity], goal: Int, today: String) {
        var sums: [String: Double] = [:], mondays: [String: String] = [:]
        for a in activities {
            let monday = mondays[a.day] ?? Day.weekStart(a.day)
            mondays[a.day] = monday
            sums[monday, default: 0] += a.minutes
        }
        let now = Day.weekStart(today)
        weeks = Set(sums.filter { Int($0.value.rounded()) >= goal && $0.key <= now }.keys)
        for start in weeks where !weeks.contains(Day.add(-7, to: start)) {
            var length = 1, next = Day.add(7, to: start)
            while weeks.contains(next) { length += 1; next = Day.add(7, to: next) }
            best = max(best, length)
            // `next` is the first week missed after this row.
            if next >= now { current = length }
        }
    }
}

// MARK: - SparkyFitness

/// The parts of GET /api/v2/exercise-entries/history that matter here.
struct SparkyPage: Decodable {
    struct Snapshot: Decodable { let name: String?; let category: String? }
    struct Entry: Decodable { let entry_time: String?; let record_timezone: String? }
    struct Session: Decodable {
        let type: String?
        let id: String
        let name: String?
        let entry_date: String?
        let entry_time: String?
        let record_timezone: String?
        let duration_minutes: Double?
        let total_duration_minutes: Double?
        let distance: Double?
        let notes: String?
        let source: String?
        let status: String?
        let exercise_snapshot: Snapshot?
        let exercises: [Entry]?
    }
    struct Pagination: Decodable { let totalCount: Int; let hasMore: Bool }

    let sessions: [Session]
    let pagination: Pagination

    var activities: [Activity] { sessions.compactMap(SparkyPage.activity) }

    private static func after(_ marker: String, in notes: String) -> String? {
        guard let range = notes.range(of: marker) else { return nil }
        let text = notes[range.upperBound...].prefix { !".,;\n".contains($0) }.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }

    static func activity(_ s: Session) -> Activity? {
        let minutes = s.duration_minutes ?? s.total_duration_minutes ?? 0
        // Sparky keeps the daily calories of Apple Health as entries without a duration.
        // Nonsense from the server is dropped: real days only, and nothing longer than a week.
        guard let day = s.entry_date.map({ String($0.prefix(10)) }), Day.isValid(day), (1...10_080).contains(minutes), s.name != "Active Calories", s.status != "planned" else { return nil }
        let notes = s.notes ?? "", name = s.name ?? s.exercise_snapshot?.name ?? "Workout"
        let first = s.exercises?.filter { $0.entry_time != nil }.min { $0.entry_time! < $1.entry_time! }
        let raw: String
        if let type = after("Activity Type: ", in: notes) ?? after("Synced from Strava. Type: ", in: notes) {
            raw = type
        } else if s.type == "preset" {
            raw = "Strength"
        } else {
            let category = s.exercise_snapshot?.category ?? ""
            raw = Sport.all.contains(Sport.category(name)) || category.isEmpty ? name : category
        }
        return Activity(id: s.id, sport: Sport.category(raw), title: name, day: day,
                        time: (s.entry_time ?? first?.entry_time).map { String($0.prefix(5)) },
                        zone: s.record_timezone ?? first?.record_timezone,
                        minutes: minutes, distanceKm: s.distance.flatMap { $0 > 0 ? $0 : nil }, source: s.source ?? "Sparky")
    }
}

enum Server {
    /// Accepts "sparky.lan", "https://sparky.lan/" and the like. Plain HTTP is refused because of the API key.
    static func url(_ text: String) -> URL? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.lowercased().hasPrefix("http://") { return nil }
        if !t.lowercased().hasPrefix("https://") { t = "https://" + t }
        while t.hasSuffix("/") { t.removeLast() }
        guard let url = URL(string: t), let host = url.host, !host.isEmpty, url.user == nil else { return nil }
        return url
    }
}

enum Version {
    /// 1.10 is newer than 1.9.
    static func isNewer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }
}

// MARK: - Export

enum Export {
    static func csv(_ list: [Activity], name: (String) -> String, comma: Bool = Locale.current.decimalSeparator == ",") -> String {
        let separator = comma ? ";" : ","
        func field(_ text: String) -> String {
            var t = text
            if let c = t.first, "=+-@\t".contains(c) { t = "'" + t } // Never run as a formula.
            return t.contains { "\",;\n\r".contains($0) } ? "\"" + t.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : t
        }
        func number(_ n: Double, _ digits: Int) -> String {
            let t = String(format: "%.\(digits)f", locale: Locale(identifier: "en_US_POSIX"), n)
            return comma ? t.replacingOccurrences(of: ".", with: ",") : t
        }
        let rows = list.map { a in
            [field(a.day), field(a.time ?? ""), field(name(a.sport)), field(a.title), number(a.minutes, 0),
             a.distanceKm.map { number($0, 2) } ?? "", field(a.source)].joined(separator: separator)
        }
        let head = ["Date", "Time", "Category", "Title", "Minutes", "Distance (km)", "Source"].joined(separator: separator)
        return "\u{FEFF}" + ([head] + rows).joined(separator: "\r\n") + "\r\n"
    }

    static func ics(_ list: [Activity], name: (String) -> String, now: Date = Date()) -> String {
        let utc = DateFormatter()
        utc.locale = Locale(identifier: "en_US_POSIX")
        utc.timeZone = TimeZone(identifier: "UTC")
        utc.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        func text(_ t: String) -> String {
            t.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;")
                .replacingOccurrences(of: ",", with: "\\,").replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "\\n")
        }
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//timoamling.no//SportMinutes//EN", "CALSCALE:GREGORIAN", "X-WR-CALNAME:Sport"]
        for a in list {
            let sport = name(a.sport), minutes = Int(a.minutes.rounded())
            lines += ["BEGIN:VEVENT", "UID:\(text(a.id))@sportminutes", "DTSTAMP:\(utc.string(from: now))"]
            if let start = a.start {
                lines += ["DTSTART:\(utc.string(from: start))", "DTEND:\(utc.string(from: start.addingTimeInterval(a.minutes * 60)))"]
            } else {
                lines += ["DTSTART;VALUE=DATE:\(a.day.replacingOccurrences(of: "-", with: ""))",
                          "DTEND;VALUE=DATE:\(Day.add(1, to: a.day).replacingOccurrences(of: "-", with: ""))"]
            }
            lines += ["SUMMARY:\(text("\(sport) (\(minutes) min)"))"]
            if a.title != a.sport { lines.append("DESCRIPTION:\(text(a.title))") }
            lines += ["CATEGORIES:\(text(sport))", "TRANSP:TRANSPARENT", "END:VEVENT"]
        }
        return (lines + ["END:VCALENDAR"]).map(fold).joined(separator: "\r\n") + "\r\n"
    }

    /// Calendar lines may hold 75 bytes at most. The rest continues on the next line after a space.
    static func fold(_ line: String) -> String {
        var out = "", size = 0
        for c in line {
            let bytes = String(c).utf8.count
            if size + bytes > 75 { out += "\r\n "; size = 1 }
            out.append(c)
            size += bytes
        }
        return out
    }
}

enum Backup {
    static let keep = 30

    static func file(_ day: String) -> String { "SportMinutes-\(day).json" }

    static func day(_ file: String) -> String? {
        guard file.hasPrefix("SportMinutes-"), file.hasSuffix(".json") else { return nil }
        let day = String(file.dropFirst(13).dropLast(5))
        return Day.isValid(day) ? day : nil
    }

    /// The files beyond the newest 30. Other files in the folder are never touched.
    static func outdated(_ files: [String]) -> [String] {
        Array(files.filter { day($0) != nil }.sorted(by: >).dropFirst(keep))
    }
}
