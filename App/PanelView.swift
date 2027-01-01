import SwiftUI

enum Look {
    static let accent = Color(red: 0.09, green: 0.71, blue: 0.62)

    static let gold = Color(red: 0.95, green: 0.68, blue: 0.12)

    static func symbol(_ sport: String) -> String {
        switch sport {
        case "Cycling": return "figure.outdoor.cycle"
        case "Running": return "figure.run"
        case "Walking": return "figure.walk"
        case "Hiking": return "figure.hiking"
        case "Swimming": return "figure.pool.swim"
        case "Strength": return "dumbbell.fill"
        case "Yoga": return "figure.yoga"
        case "Rowing": return "figure.rower"
        case "Skiing": return "figure.skiing.downhill"
        default: return "figure.mixed.cardio"
        }
    }

    static func color(_ sport: String) -> Color {
        switch sport {
        case "Cycling": return accent
        case "Running": return .orange
        case "Walking": return .blue
        case "Hiking": return .brown
        case "Swimming": return .cyan
        case "Strength": return .pink
        case "Yoga": return .purple
        case "Rowing": return .indigo
        case "Skiing": return .teal
        default: return .gray
        }
    }
}

/// Dates are kept as days in UTC, so they are also formatted in UTC.
enum Show {
    private static func make(_ template: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.timeZone = Day.calendar.timeZone
        f.dateFormat = template
        return f
    }
    private static let long = make("EEEE, d MMMM"), short = make("d MMM"), monthName = make("MMMM yyyy")

    static func day(_ day: String) -> String { long.string(from: Day.utc(day)) }
    static func brief(_ day: String) -> String { short.string(from: Day.utc(day)) }
    static func month(_ month: String) -> String { monthName.string(from: Day.utc(month + "-01")) }
}

struct PanelView: View {
    @ObservedObject var model: Model
    let showSettings: () -> Void
    let showExport: () -> Void
    var showAbout: () -> Void = {}
    @State var editing: Activity?

    var body: some View {
        Group {
            if let activity = editing {
                EditView(model: model, activity: activity) { editing = nil }
            } else {
                overview
            }
        }
        .frame(width: 320)
    }

    private var overview: some View {
        let week = model.week(model.selected)
        return VStack(alignment: .leading, spacing: 12) {
            WeekView(model: model, week: week)
            CrownView(crowns: model.crowns)
            Divider()
            MonthView(model: model)
            Divider()
            DayView(model: model) { editing = $0 }
            if !model.notice.isEmpty {
                HStack(alignment: .top) {
                    Text(model.notice).font(.caption).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button { model.dismissNotice() } label: { Image(systemName: "xmark") }.buttonStyle(.plain).accessibilityLabel("Dismiss")
                }
                .padding(8).background(.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
            }
            if let version = model.update { updateBanner(version) }
            Divider()
            footer
        }
        .padding(14)
    }

    private func updateBanner(_ version: String) -> some View {
        HStack {
            Text(model.updating ? "Installing \(version) …" : model.updateStatus.isEmpty ? "Version \(version) is available" : model.updateStatus)
                .font(.caption).fixedSize(horizontal: false, vertical: true)
            Spacer()
            if model.updating { ProgressView().controlSize(.small) } else { Button("Update") { model.installUpdate() }.controlSize(.small) }
        }
        .padding(8).background(Look.accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
    }

    private var footer: some View {
        HStack(spacing: 14) {
            icon("plus", "Add activity") { editing = Model.blank(model.selected, now: Date(), today: model.today) }
            icon("square.and.arrow.up", "Export", action: showExport)
            Spacer(minLength: 4)
            status
            Spacer(minLength: 4)
            icon("arrow.triangle.2.circlepath", "Sync now") { model.sync() }.disabled(model.syncing || !model.configured)
            Menu {
                Button("Settings …", action: showSettings)
                Button("About SportMinutes", action: showAbout)
                Divider()
                Button("Quit SportMinutes") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "gearshape").font(.system(size: 14))
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .foregroundStyle(.secondary).help("Settings, About, Quit").accessibilityLabel("Menu")
        }
    }

    @ViewBuilder private var status: some View {
        if !model.configured {
            Button("Connect Sparky …", action: showSettings).buttonStyle(.link).font(.caption)
        } else {
            let error = model.syncError.isEmpty ? model.backupError : model.syncError
            Group {
                if model.syncing {
                    Text("Syncing …")
                } else if !error.isEmpty {
                    Text(error).foregroundStyle(.red).help(error)
                } else if let last = model.store.lastSync {
                    Text("Synced \(last.formatted(.relative(presentation: .named).locale(Locale(identifier: "en_GB"))))")
                }
            }
            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(2)
        }
    }

    private func icon(_ name: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: 14)).frame(width: 20, height: 20).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(.secondary).help(label).accessibilityLabel(label)
    }
}

struct WeekView: View {
    @ObservedObject var model: Model
    let week: WeekSummary

    private var isNow: Bool { week.days.contains(model.today) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                ring
                VStack(alignment: .leading, spacing: 3) {
                    Text(isNow ? "This week" : "\(Show.brief(week.days[0])) – \(Show.brief(week.days[6]))")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(week.total)").font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text("/ \(week.goal) min").foregroundStyle(.secondary)
                    }
                    Text(detail).font(.callout).foregroundStyle(week.left == 0 ? Look.accent : .primary)
                }
                Spacer(minLength: 0)
            }
            if !week.rows.isEmpty {
                let top = max(1, week.rows.map { max($0.minutes, $0.goal ?? 0) }.max() ?? 1)
                VStack(spacing: 7) { ForEach(week.rows) { row($0, top: top) } }
            }
        }
    }

    private var detail: String {
        if week.left == 0 { return "Goal reached" }
        if week.daysLeft == 0 || !isNow { return "\(week.left) min short" }
        let days = week.daysLeft == 1 ? "last day" : "\(week.daysLeft) days left"
        return "\(week.left) min · \(days)" + (week.daysLeft > 1 ? " · \(week.perDay)/day" : "")
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 8)
            Circle().trim(from: 0, to: week.fraction)
                .stroke(Look.accent, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90))
            Text("\(week.goal > 0 ? week.total * 100 / week.goal : 0)%").font(.system(size: 14, weight: .medium, design: .rounded)).monospacedDigit()
        }
        .frame(width: 66, height: 66).padding(4)
        .accessibilityElement().accessibilityLabel("\(week.total) of \(week.goal) minutes")
    }

    private func row(_ row: WeekSummary.Row, top: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: Look.symbol(row.sport)).foregroundStyle(Look.color(row.sport)).frame(width: 18)
            Text(model.store.name(row.sport)).lineLimit(1).frame(width: 84, alignment: .leading)
            GeometryReader { area in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary).frame(width: area.size.width * CGFloat(row.goal ?? top) / CGFloat(top))
                    Capsule().fill(Look.color(row.sport)).frame(width: row.minutes > 0 ? max(6, area.size.width * CGFloat(row.minutes) / CGFloat(top)) : 0)
                }
            }
            .frame(height: 6)
            Text(row.goal.map { "\(row.minutes)/\($0)" } ?? "\(row.minutes)").monospacedDigit().foregroundStyle(.secondary)
                .frame(minWidth: 52, alignment: .trailing)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }
}

/// Weeks in a row with the goal reached, the best row and all of them together.
struct CrownView: View {
    let crowns: Crowns

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "crown.fill").foregroundStyle(crowns.weeks.isEmpty ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Look.gold)).frame(width: 18)
            if crowns.weeks.isEmpty {
                Text("No week reached yet").foregroundStyle(.secondary)
            } else {
                Text(crowns.current == 1 ? "1 week in a row" : "\(crowns.current) weeks in a row").fontWeight(.medium)
                Spacer(minLength: 4)
                Text("Best \(crowns.best) · Total \(crowns.weeks.count)").monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 7).padding(.horizontal, 8)
        .background(Look.gold.opacity(crowns.weeks.isEmpty ? 0.06 : 0.14), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }
}

struct MonthView: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(Show.month(model.month)).fontWeight(.semibold)
                Spacer()
                arrow("chevron.left", "Previous month") { model.month = Day.month(model.month + "-01", add: -1) }
                arrow("circle.fill", "Today", size: 6) { model.selected = model.today; model.month = Day.month(model.today) }
                arrow("chevron.right", "Next month") { model.month = Day.month(model.month + "-01", add: 1) }
            }
            .padding(.bottom, 2)
            HStack(spacing: 0) {
                Color.clear.frame(width: 24, height: 1)
                ForEach(["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"], id: \.self) {
                    Text($0).font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            ForEach(Day.grid(model.month), id: \.[0]) { week in
                HStack(spacing: 0) {
                    Group {
                        if model.crowns.weeks.contains(week[0]) {
                            Image(systemName: "crown.fill").font(.system(size: 10)).foregroundStyle(Look.gold)
                                .help("Goal reached in week \(Day.weekNumber(week[0]))").accessibilityLabel("Goal reached")
                        } else {
                            Text("\(Day.weekNumber(week[0]))").font(.caption2).foregroundStyle(.tertiary).monospacedDigit()
                        }
                    }
                    .frame(width: 24)
                    ForEach(week, id: \.self) { cell($0) }
                }
                .background(week.contains(model.selected) ? AnyShapeStyle(.quaternary.opacity(0.5)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 7))
            }
        }
    }

    private func cell(_ day: String) -> some View {
        let list = model.byDay[day] ?? [], isToday = day == model.today, isSelected = day == model.selected
        var sports: [String] = []
        for a in list where !sports.contains(a.sport) { sports.append(a.sport) }
        return Button { model.selected = day } label: {
            VStack(spacing: 2) {
                Text("\(Int(day.suffix(2)) ?? 0)").font(.system(size: 12, weight: isToday ? .bold : .regular)).monospacedDigit()
                    .foregroundStyle(isToday ? AnyShapeStyle(.white) : day.hasPrefix(model.month) ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                    .frame(width: 21, height: 21)
                    .background(isToday ? AnyShapeStyle(Look.accent) : AnyShapeStyle(.clear), in: Circle())
                    .overlay { if isSelected { Circle().strokeBorder(isToday ? Color.white.opacity(0.8) : Look.accent, lineWidth: 1.5) } }
                HStack(spacing: 2) { ForEach(sports.prefix(3), id: \.self) { Circle().fill(Look.color($0)).frame(width: 4, height: 4) } }
                    .frame(height: 4)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 2).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(Show.day(day)), \(Int(list.reduce(0) { $0 + $1.minutes }.rounded())) minutes")
    }

    private func arrow(_ name: String, _ label: String, size: CGFloat = 11, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: size, weight: .semibold)).frame(width: 22, height: 18).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(.secondary).help(label).accessibilityLabel(label)
    }
}

struct DayView: View {
    @ObservedObject var model: Model
    let edit: (Activity) -> Void

    var body: some View {
        let list = model.byDay[model.selected] ?? []
        VStack(alignment: .leading, spacing: 7) {
            Text(Show.day(model.selected)).font(.caption).foregroundStyle(.secondary)
            if list.isEmpty { Text("No activity").font(.callout).foregroundStyle(.tertiary) }
            ForEach(list) { a in
                HStack(spacing: 8) {
                    Image(systemName: Look.symbol(a.sport)).foregroundStyle(Look.color(a.sport)).frame(width: 18)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(a.title == a.sport ? model.store.name(a.sport) : a.title).lineLimit(1)
                        Text(subtitle(a)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Text("\(Int(a.minutes.rounded())) min").monospacedDigit()
                    if a.isManual {
                        Button { edit(a) } label: { Image(systemName: "pencil") }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Edit")
                    }
                }
                .font(.callout)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func subtitle(_ a: Activity) -> String {
        let source = a.source == "HealthKit" ? "Apple Health" : a.source
        return [a.time, a.distanceKm.map { String(format: "%.1f km", $0) }, source].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Adds or changes an activity entered by hand.
struct EditView: View {
    @ObservedObject var model: Model
    @State var activity: Activity
    let close: () -> Void
    @State private var date = Date()
    @State private var minutes = 30

    private var exists: Bool { model.store.manual.contains { $0.id == activity.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(exists ? "Edit activity" : "Add activity").font(.headline)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    Text("Category")
                    Picker("Category", selection: $activity.sport) { ForEach(model.sports, id: \.self) { Text(model.store.name($0)).tag($0) } }.labelsHidden()
                }
                GridRow {
                    Text("Minutes")
                    HStack {
                        TextField("Minutes", value: $minutes, format: .number).labelsHidden().frame(width: 60)
                        Stepper("Minutes", value: $minutes, in: 1...1440, step: 5).labelsHidden()
                    }
                }
                GridRow {
                    Text("Start")
                    DatePicker("Start", selection: $date).datePickerStyle(.stepperField).labelsHidden()
                }
                GridRow {
                    Text("Title")
                    TextField("Title", text: $activity.title, prompt: Text("Optional")).labelsHidden()
                }
            }
            HStack {
                if exists { Button("Delete", role: .destructive) { model.delete(activity); close() } }
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut(.defaultAction).disabled(!(1...1440).contains(minutes))
            }
        }
        .padding(14)
        .onAppear {
            date = activity.start ?? date
            minutes = Int(activity.minutes)
            if activity.title == activity.sport { activity.title = "" }
        }
    }

    private func save() {
        var a = activity
        a.day = Day.of(date)
        let t = Calendar.current.dateComponents([.hour, .minute], from: date)
        a.time = String(format: "%02d:%02d", t.hour ?? 0, t.minute ?? 0)
        a.zone = TimeZone.current.identifier
        a.minutes = Double(minutes)
        a.title = a.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if a.title.isEmpty { a.title = a.sport }
        model.put(a)
        model.selected = a.day
        model.month = Day.month(a.day)
        close()
    }
}

extension Model {
    /// A new entry on the selected day: half an hour that ends now, or at noon on other days.
    static func blank(_ day: String, now: Date, today: String) -> Activity {
        let t = Calendar.current.dateComponents([.hour, .minute], from: now.addingTimeInterval(-1800))
        let time = day == today && Day.of(now.addingTimeInterval(-1800)) == today ? String(format: "%02d:%02d", t.hour ?? 12, t.minute ?? 0) : "12:00"
        return Activity(id: UUID().uuidString, sport: "Cycling", title: "", day: day, time: time, zone: TimeZone.current.identifier,
                        minutes: 30, distanceKm: nil, source: Activity.manual)
    }
}
