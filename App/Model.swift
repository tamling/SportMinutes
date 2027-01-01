import AppKit
import ServiceManagement

/// The data file and its backups.
struct Files {
    let folder: URL
    var data: URL { folder.appendingPathComponent("data.json") }
    var backups: URL { folder.appendingPathComponent("Backups") }

    static let standard = Files(folder: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("SportMinutes"))

    func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// The newest readable backup, after the data file turned out to be damaged.
    func newestBackup() -> (day: String, store: Store)? {
        for (day, url) in list(backups) {
            if let store = try? Store.decode(Data(contentsOf: url)) { return (day, store) }
        }
        return nil
    }

    func list(_ folder: URL) -> [(day: String, url: URL)] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .compactMap { name in Backup.day(name).map { ($0, folder.appendingPathComponent(name)) } }
            .sorted { $0.day > $1.day }
    }

    func backUp(_ data: Data, day: String, to folder: URL) throws {
        try write(data, to: folder.appendingPathComponent(Backup.file(day)))
        for name in Backup.outdated(try FileManager.default.contentsOfDirectory(atPath: folder.path)) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }
}

@MainActor
final class Model: ObservableObject {
    @Published private(set) var store = Store()
    @Published private(set) var activities: [Activity] = []
    @Published private(set) var byDay: [String: [Activity]] = [:]
    @Published private(set) var crowns = Crowns()
    @Published private(set) var today = Day.of(Date())
    @Published var selected = Day.of(Date())
    @Published var month = Day.month(Day.of(Date()))
    @Published private(set) var syncing = false
    @Published private(set) var syncError = ""
    @Published private(set) var backupError = ""
    @Published private(set) var lastBackup: Date?
    @Published private(set) var notice = ""
    @Published private(set) var hasKey = false
    /// The version of a newer release, if there is one.
    @Published private(set) var update: String?
    @Published private(set) var updating = false
    @Published private(set) var updateStatus = ""

    private let files: Files
    private var key: String?
    private var timer: Timer?
    private var lastBackupData: Data?
    private var lastBackupDay = ""
    private var lastTry = Date.distantPast
    private var lastUpdateCheck = Date.distantPast

    init(files: Files = .standard) { self.files = files }

    var thisWeek: WeekSummary { week(today) }
    func week(_ day: String) -> WeekSummary { WeekSummary(of: day, activities: activities, settings: store.settings, today: today) }
    var configured: Bool { hasKey && Server.url(store.settings.server) != nil }

    /// Every category that has data or belongs to the standard ones.
    var sports: [String] {
        let used = Set((store.synced + store.manual).map(\.sport))
        return Sport.all + used.subtracting(Sport.all).sorted()
    }

    // MARK: Start

    func launch() {
        load()
        key = KeyStore.read()
        hasKey = !(key ?? "").isEmpty
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        tick()
    }

    private func load() {
        defer { refresh() }
        guard FileManager.default.fileExists(atPath: files.data.path) else { return }
        do {
            store = try Store.decode(Data(contentsOf: files.data))
        } catch {
            // Keep the damaged file and go on with the newest backup.
            let name = "data-damaged-\(Int(Date().timeIntervalSince1970)).json"
            try? FileManager.default.moveItem(at: files.data, to: files.folder.appendingPathComponent(name))
            if let backup = files.newestBackup() {
                store = backup.store
                notice = "The data file was damaged. Restored the backup of \(backup.day)."
                save()
            } else {
                notice = "The data file was damaged and there is no backup. It was kept as \(name)."
            }
        }
    }

    private func tick() {
        let day = Day.of(Date())
        if day != today {
            if selected == today { selected = day; month = Day.month(day) }
            today = day
            refresh()
        }
        backUp()
        if Date().timeIntervalSince(lastTry) > 30 * 60 { sync() }
        if Date().timeIntervalSince(lastUpdateCheck) > 86400 { checkForUpdate() }
    }

    /// Called when the panel opens.
    func opened() {
        tick()
        selected = today
        month = Day.month(today)
        if Date().timeIntervalSince(lastTry) > 10 * 60 { sync() }
    }

    private func refresh() {
        activities = store.counted()
        byDay = Dictionary(grouping: activities, by: \.day)
        crowns = Crowns(activities: activities, goal: store.settings.weeklyGoal, today: today)
    }

    private func save() {
        refresh()
        do {
            try files.write(store.encoded(), to: files.data)
        } catch {
            notice = "Could not save: \(error.localizedDescription)"
        }
    }

    func dismissNotice() { notice = "" }

    // MARK: Sync

    func sync() {
        guard !syncing, let key = key, !key.isEmpty, let server = Server.url(store.settings.server) else { return }
        syncing = true
        lastTry = Date()
        // Once a week everything, otherwise the last 45 days.
        let full = store.lastFullSync.map { Date().timeIntervalSince($0) > 7 * 86400 } ?? true
        let allowUntrusted = store.settings.allowUntrusted
        let cutoff = full ? nil : Day.add(-45, to: today)
        Task {
            do {
                let fetched = try await Sparky.fetch(server: server, key: key, allowUntrusted: allowUntrusted, from: cutoff)
                // A full sync covers what the server has. Anything older than that stays.
                store.merge(fetched, from: cutoff ?? fetched.map(\.day).min() ?? Day.add(1, to: today))
                store.lastSync = Date()
                if full { store.lastFullSync = Date() }
                syncError = ""
                save()
                backUp()
            } catch {
                syncError = Model.explain(error)
            }
            syncing = false
        }
    }

    private static func explain(_ error: Error, server: String = "Sparky") -> String {
        guard let e = error as? URLError else { return error.localizedDescription }
        switch e.code {
        case .timedOut, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .networkConnectionLost, .notConnectedToInternet:
            return "\(server) is not reachable." + (server == "Sparky" ? " At home or on VPN?" : "")
        case .secureConnectionFailed:
            return "\(server) refused the secure connection. Is the address complete, for example with .lan?"
        case .serverCertificateUntrusted, .serverCertificateHasUnknownRoot, .serverCertificateHasBadDate, .serverCertificateNotYetValid:
            return "This Mac does not trust the certificate of \(server)"
        default: return e.localizedDescription
        }
    }

    func allowUntrusted(_ on: Bool) {
        change { $0.allowUntrusted = on }
        sync()
    }

    /// Saves address and key, then syncs everything. An empty key keeps the stored one.
    func connect(server: String, key new: String) {
        guard Server.url(server) != nil else { syncError = "Enter the address of Sparky with https://"; return }
        let trimmed = new.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            do { try KeyStore.write(trimmed) } catch { syncError = error.localizedDescription; return }
            key = trimmed
            hasKey = true
        }
        guard hasKey else { syncError = "Enter the API key"; return }
        store.settings.server = server.trimmingCharacters(in: .whitespacesAndNewlines)
        store.lastFullSync = nil
        save()
        sync()
    }

    // MARK: Changes

    func change(_ edit: (inout Settings) -> Void) {
        edit(&store.settings)
        save()
    }

    func put(_ activity: Activity) {
        store.manual.removeAll { $0.id == activity.id }
        store.manual.append(activity)
        save()
    }

    func delete(_ activity: Activity) {
        store.manual.removeAll { $0.id == activity.id }
        save()
    }

    // MARK: Backup

    /// Today's backup in the app folder and in the chosen folder, renewed whenever something changed.
    func backUp(force: Bool = false) {
        guard !(store.manual.isEmpty && store.synced.isEmpty), let data = try? store.encoded() else { return }
        guard force || data != lastBackupData || today != lastBackupDay || !backupError.isEmpty else { return }
        do {
            try files.backUp(data, day: today, to: files.backups)
            if let path = store.settings.backupFolder {
                var isFolder: ObjCBool = false
                // Never create the folder: an unmounted volume would leave a wrong one behind.
                guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue else {
                    throw AppError("Backup folder not available: \(path)")
                }
                try files.backUp(data, day: today, to: URL(fileURLWithPath: path))
            }
            (lastBackupData, lastBackupDay, lastBackup, backupError) = (data, today, Date(), "")
        } catch {
            backupError = error.localizedDescription
        }
    }

    var backupList: [(day: String, url: URL)] {
        var all = files.list(files.backups)
        if let path = store.settings.backupFolder {
            let days = Set(all.map(\.day))
            all += files.list(URL(fileURLWithPath: path)).filter { !days.contains($0.day) }
        }
        return all.sorted { $0.day > $1.day }
    }

    func restore(_ url: URL) {
        do {
            let old = try Store.decode(Data(contentsOf: url))
            // What is replaced now stays available next to the data file.
            try files.write(store.encoded(), to: files.folder.appendingPathComponent("before-restore.json"))
            let folder = store.settings.backupFolder
            store = old
            store.settings.backupFolder = folder
            store.lastFullSync = nil
            save()
            notice = "Backup restored."
        } catch {
            notice = "Could not restore: \(error.localizedDescription)"
        }
    }

    // MARK: Updates

    /// Once a day without a word unless there is something new, or by hand with an answer.
    func checkForUpdate(byHand: Bool = false) {
        guard !updating else { return }
        lastUpdateCheck = Date()
        if byHand { updateStatus = "Checking …" }
        Task {
            do {
                let latest = try await Updater.latest()
                update = Version.isNewer(latest, than: Updater.current) ? latest : nil
                updateStatus = byHand && update == nil ? "Up to date" : ""
            } catch {
                if byHand { updateStatus = Model.explain(error, server: "GitHub") }
            }
        }
    }

    func installUpdate() {
        guard !updating else { return }
        updating = true
        updateStatus = ""
        backUp(force: true)
        Task {
            do { try await Updater.install(log: files.folder.appendingPathComponent("update.log")) } catch { updateStatus = Model.explain(error, server: "GitHub") }
            updating = false
        }
    }

    // MARK: Login item

    var startsAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            if newValue { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
        }
    }

    /// Sample data for the preview images.
    func preview(_ store: Store, today: String, error: String = "", update: String? = nil) {
        self.store = store
        (self.today, selected, month, syncError, hasKey) = (today, today, Day.month(today), error, true)
        self.update = update
        refresh()
    }
}
