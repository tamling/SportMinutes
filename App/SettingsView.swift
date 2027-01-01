import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var model: Model
    @State var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            general.tabItem { Label("Goal", systemImage: "target") }.tag(0)
            SparkySettings(model: model).tabItem { Label("Sparky", systemImage: "arrow.triangle.2.circlepath") }.tag(1)
            categories.tabItem { Label("Categories", systemImage: "list.bullet") }.tag(2)
            BackupSettings(model: model).tabItem { Label("Backup", systemImage: "externaldrive") }.tag(3)
        }
        .frame(width: 480, height: 420)
    }

    private func setting<T>(_ path: WritableKeyPath<Settings, T>) -> Binding<T> {
        Binding(get: { model.store.settings[keyPath: path] }, set: { value in model.change { $0[keyPath: path] = value } })
    }

    private var general: some View {
        Form {
            Section {
                LabeledContent("Minutes per week") {
                    HStack {
                        TextField("Minutes per week", value: Binding(get: { model.store.settings.weeklyGoal }, set: { v in model.change { $0.weeklyGoal = min(max(v, 1), 10_080) } }), format: .number)
                            .labelsHidden().multilineTextAlignment(.trailing).frame(width: 70)
                        Stepper("Minutes per week", value: setting(\.weeklyGoal), in: 1...10_080, step: 10).labelsHidden()
                    }
                }
                Picker("Menu bar", selection: setting(\.title)) {
                    ForEach(Settings.Title.allCases, id: \.self) { style in
                        Text(style == .icon ? "Icon only" : model.thisWeek.title(style)).tag(style)
                    }
                }
                Toggle("Start at login", isOn: Binding(get: { model.startsAtLogin }, set: { model.startsAtLogin = $0 }))
            }
            Section {
                LabeledContent("Version \(Updater.current)") {
                    if model.updating { ProgressView().controlSize(.small) }
                    Text(model.updating ? "Installing, the app restarts by itself" : model.updateStatus)
                    if let version = model.update {
                        Button("Update to \(version)") { model.installUpdate() }.disabled(model.updating)
                    } else {
                        Button("Check for updates") { model.checkForUpdate(byHand: true) }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var categories: some View {
        Form {
            Section {
                ForEach(model.sports, id: \.self) { sport in
                    HStack {
                        Image(systemName: Look.symbol(sport)).foregroundStyle(Look.color(sport)).frame(width: 20)
                        TextField(sport, text: Binding(get: { model.store.settings.names[sport] ?? "" }, set: { v in model.change { $0.names[sport] = v.isEmpty ? nil : v } }), prompt: Text(sport))
                            .labelsHidden()
                        TextField("Goal", value: Binding(get: { model.store.settings.sportGoals[sport] }, set: { v in model.change { $0.sportGoals[sport] = (v ?? 0) > 0 ? v : nil } }), format: .number, prompt: Text("–"))
                            .labelsHidden().multilineTextAlignment(.trailing).frame(width: 60)
                        Toggle("Count", isOn: Binding(get: { !model.store.settings.hidden.contains(sport) },
                                                      set: { on in model.change { if on { $0.hidden.remove(sport) } else { $0.hidden.insert(sport) } } }))
                            .labelsHidden()
                    }
                }
            } header: {
                HStack {
                    Text("Name")
                    Spacer()
                    Text("Min/week")
                    Text("Count").padding(.leading, 8)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct SparkySettings: View {
    @ObservedObject var model: Model
    @State private var server = ""
    @State private var key = ""

    var body: some View {
        Form {
            Section {
                TextField("Address", text: $server, prompt: Text("https://sparky.example.lan"))
                SecureField("API key", text: $key, prompt: Text(model.hasKey ? "Saved in the keychain" : "From Sparky: Settings > API Key Management"))
                Toggle("Accept untrusted certificate", isOn: Binding(get: { model.store.settings.allowUntrusted }, set: { model.allowUntrusted($0) }))
                HStack {
                    status
                    Spacer()
                    Button("Connect") { model.connect(server: server, key: key); key = "" }
                        .keyboardShortcut(.defaultAction).disabled(model.syncing || server.isEmpty || (key.isEmpty && !model.hasKey))
                }
            } footer: {
                Text("An API key with read access is enough.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { server = model.store.settings.server }
    }

    @ViewBuilder private var status: some View {
        if model.syncing {
            ProgressView().controlSize(.small)
            Text("Syncing …").foregroundStyle(.secondary)
        } else if !model.syncError.isEmpty {
            Text(model.syncError).foregroundStyle(.red)
        } else if model.store.lastSync != nil && model.configured {
            Label("Connected, \(model.store.synced.count) activities", systemImage: "checkmark.circle.fill").foregroundStyle(Look.accent)
        }
    }
}

private struct BackupSettings: View {
    @ObservedObject var model: Model
    @State private var chosen = ""
    @State private var asking = false

    var body: some View {
        let list = model.backupList
        Form {
            Section {
                LabeledContent("Last backup") {
                    if !model.backupError.isEmpty {
                        Text(model.backupError).foregroundStyle(.red)
                    } else {
                        Text(list.first?.day ?? "None yet")
                    }
                }
                LabeledContent("Second folder") {
                    Text(model.store.settings.backupFolder ?? "None").lineLimit(1).truncationMode(.middle)
                    if model.store.settings.backupFolder != nil { Button("Remove") { model.change { $0.backupFolder = nil }; model.backUp(force: true) } }
                    Button("Choose …", action: choose)
                }
                HStack { Spacer(); Button("Back up now") { model.backUp(force: true) } }
            } footer: {
                Text("Every day, the last 30 are kept.").font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Picker("Restore", selection: $chosen) {
                    Text("Choose a day").tag("")
                    ForEach(list, id: \.day) { Text($0.day).tag($0.day) }
                }
                HStack { Spacer(); Button("Restore …") { asking = true }.disabled(chosen.isEmpty) }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Replace the current data with the backup of \(chosen)?", isPresented: $asking) {
            Button("Restore") { if let hit = list.first(where: { $0.day == chosen }) { model.restore(hit.url) }; chosen = "" }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.change { $0.backupFolder = url.path }
        model.backUp(force: true)
    }
}

struct ExportView: View {
    enum Format: String, CaseIterable { case csv = "CSV", ics = "Calendar (.ics)" }

    @ObservedObject var model: Model
    @State private var from = Date()
    @State private var to = Date()
    @State private var format = Format.csv
    @State private var error = ""

    private var list: [Activity] {
        let (a, b) = (Day.of(from), Day.of(to))
        return model.activities.filter { $0.day >= a && $0.day <= b }
    }

    var body: some View {
        Form {
            Picker("Format", selection: $format) { ForEach(Format.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            LabeledContent("Period") {
                ForEach(["Week", "Month", "Year", "All"], id: \.self) { name in Button(name) { pick(name) } }
            }
            DatePicker("From", selection: $from, displayedComponents: .date)
            DatePicker("To", selection: $to, displayedComponents: .date)
            HStack {
                Text(error.isEmpty ? "\(list.count) activities, \(Int(list.reduce(0) { $0 + $1.minutes }.rounded())) min" : error)
                    .foregroundStyle(error.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                Spacer()
                Button("Export …", action: save).keyboardShortcut(.defaultAction).disabled(list.isEmpty)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 270)
        .onAppear { pick("Month") }
    }

    private func local(_ day: String) -> Date {
        let p = day.split(separator: "-").compactMap { Int($0) }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) ?? Date()
    }

    private func pick(_ name: String) {
        let today = model.today
        to = local(today)
        switch name {
        case "Week": from = local(Day.weekStart(today))
        case "Month": from = local(today.prefix(7) + "-01")
        case "Year": from = local(today.prefix(4) + "-01-01")
        default: from = local(model.activities.first?.day ?? today); to = local(max(today, model.activities.last?.day ?? today))
        }
    }

    private func save() {
        let list = self.list, store = model.store
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Sport \(Day.of(from)) to \(Day.of(to)).\(format == .csv ? "csv" : "ics")"
        panel.allowedContentTypes = [format == .csv ? .commaSeparatedText : (UTType(filenameExtension: "ics") ?? .data)]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let text = format == .csv ? Export.csv(list, name: store.name) : Export.ics(list, name: store.name)
            try Data(text.utf8).write(to: url, options: .atomic)
            error = ""
        } catch { self.error = error.localizedDescription }
    }
}
