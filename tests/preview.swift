
@MainActor
func render<V: View>(_ name: String, _ view: V, dark: Bool = false) {
    let controller = NSHostingController(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
    controller.sizingOptions = .preferredContentSize
    let window = NSWindow(contentViewController: controller)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.makeKeyAndOrderFront(nil)
    RunLoop.main.run(until: Date().addingTimeInterval(1.5))
    let content = window.contentView!
    let image = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
    content.cacheDisplay(in: content.bounds, to: image)
    try! image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(CommandLine.arguments[1])/\(name).png"))
    print(name, content.bounds.size)
    window.orderOut(nil)
}

@MainActor
func sample(_ count: Int, error: String = "") -> Model {
    let model = Model(files: Files(folder: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("data")))
    let list: [(String, String, String, String, Double, Double?)] = [
        ("2026-12-28", "18:10", "Cycling", "Zwift - Watopia", 42, 21.4), ("2026-12-30", "17:30", "Strength", "Strength", 20, nil),
        ("2026-12-31", "11:00", "Walking", "Walking", 15, 1.3), ("2027-01-01", "09:05", "Cycling", "Zwift - Tick Tock in Watopia with a long name", 18, 9.2),
        ("2027-01-01", "12:40", "Walking", "Walking", 12, 1.0), ("2027-01-05", "18:00", "Running", "Running", 30, 5), ("2026-12-20", "10:00", "Cycling", "Ride", 65, 30)]
    var store = Store()
    store.synced = list.prefix(count).enumerated().map { i, a in
        Activity(id: "\(i)", sport: a.2, title: a.3, day: a.0, time: a.1, zone: nil, minutes: a.4, distanceKm: a.5, source: i % 2 == 0 ? "Strava" : "HealthKit")
    }
    if count > 0 {
        store.manual = [Activity(id: "m", sport: "Yoga", title: "Yoga", day: "2027-01-01", time: "20:00", zone: nil, minutes: 10, distanceKm: nil, source: Activity.manual)]
        store.manual += ["2026-12-23", "2026-12-16", "2026-12-09", "2026-11-04", "2026-10-28", "2026-10-21", "2026-10-14", "2026-10-07", "2026-09-02"].map {
            Activity(id: $0, sport: "Cycling", title: "Cycling", day: $0, time: "18:00", zone: nil, minutes: 155, distanceKm: nil, source: Activity.manual)
        }
        store.settings.sportGoals = ["Strength": 40]
    }
    store.settings.server = "https://sparky.example.lan"
    store.lastSync = Date().addingTimeInterval(-300)
    model.preview(store, today: "2027-01-01", error: error, update: count == 0 ? "1.2" : nil)
    return model
}

MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.accessory)
    let model = sample(7)
    render("week", PanelView(model: model, showSettings: {}, showExport: {}))
    render("week-dark", PanelView(model: model, showSettings: {}, showExport: {}), dark: true)
    render("empty", PanelView(model: sample(0, error: "Sparky is not reachable. At home or on VPN?"), showSettings: {}, showExport: {}))
    model.month = "2026-12"
    render("december", PanelView(model: model, showSettings: {}, showExport: {}))
    render("edit", PanelView(model: model, showSettings: {}, showExport: {}, editing: model.store.manual[0]))
    for (i, name) in ["goal", "sparky", "categories", "backup"].enumerated() { render("settings-\(name)", SettingsView(model: model, tab: i)) }
    render("export", ExportView(model: model))
    render("icons", HStack { ForEach([0, 0.1, 0.63, 1], id: \.self) { Image(nsImage: RingIcon.make($0)) } }.padding())
}
