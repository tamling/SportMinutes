import AppKit
import Combine
import SwiftUI

/// The weekly progress as a ring around a dot, drawn as a template for light and dark menu bars.
enum RingIcon {
    static func make(_ fraction: Double) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY), radius: CGFloat = 6.5
            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
            track.lineWidth = 2.5
            NSColor.black.withAlphaComponent(0.3).setStroke()
            track.stroke()
            NSColor.black.set()
            if fraction > 0 {
                let arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: 90 - 360 * min(fraction, 0.9999), clockwise: true)
                arc.lineWidth = 2.5
                arc.lineCapStyle = .round
                arc.stroke()
            }
            if fraction >= 1 { NSBezierPath(ovalIn: NSRect(x: center.x - 2.5, y: center.y - 2.5, width: 5, height: 5)).fill() }
            return true
        }
        image.isTemplate = true
        return image
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = Model()
    private lazy var panel = DropPanel(model: model, showSettings: { [weak self] in self?.showSettings() }, showExport: { [weak self] in self?.showExport() },
                                       showAbout: { [weak self] in self?.showAbout() })
    private var item: NSStatusItem!
    private var watch: AnyCancellable?
    private var shown: (title: String, fraction: Double)?
    private var windows: [String: NSWindow] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.menu()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "SportMinutes"
        if let button = item.button {
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: 0, weight: .regular)
            button.target = self
            button.action = #selector(pressed)
            _ = button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        }
        watch = model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateItem() }
        model.launch()
        updateItem()
        // Installs the newest release right away: open -a SportMinutes --args --update
        if CommandLine.arguments.contains("--update") { return model.installUpdate() }
        if !UserDefaults.standard.bool(forKey: "welcomed") {
            UserDefaults.standard.set(true, forKey: "welcomed")
            model.startsAtLogin = true
            showSettings(tab: 1)
        }
    }

    /// Opening the app again shows the settings, even if the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    /// Text fields need an Edit menu for copy and paste, although the menu itself is never visible.
    private static func menu() -> NSMenu {
        let main = NSMenu(), app = NSMenuItem(), edit = NSMenuItem()
        app.submenu = NSMenu()
        app.submenu?.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        app.submenu?.addItem(withTitle: "Quit SportMinutes", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        edit.submenu = NSMenu(title: "Edit")
        edit.submenu?.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.submenu?.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.submenu?.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.submenu?.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(app)
        main.addItem(edit)
        return main
    }

    private func updateItem() {
        let week = model.thisWeek, title = week.title(model.store.settings.title)
        if let s = shown, s.title == title, s.fraction == week.fraction { return }
        shown = (title, week.fraction)
        item.button?.image = RingIcon.make(week.fraction)
        item.button?.title = title.isEmpty ? "" : " " + title
        item.button?.setAccessibilityLabel("SportMinutes, \(week.total) of \(week.goal) minutes")
    }

    @objc private func pressed() {
        guard let button = item.button, let window = button.window else { return }
        if NSApp.currentEvent?.type == .rightMouseDown { return quitMenu(button) }
        if panel.wasOpen { return panel.close() }
        model.opened()
        let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
        panel.open(below: NSPoint(x: frame.midX, y: frame.minY + 1))
    }

    private func quitMenu(_ button: NSStatusBarButton) {
        panel.close()
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings …", action: #selector(openSettings), keyEquivalent: "").target = self
        menu.addItem(withTitle: "About SportMinutes", action: #selector(showAbout), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit SportMinutes", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 5), in: button)
    }

    @objc private func showAbout() {
        panel.close()
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        let base: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: center]
        let credits = NSMutableAttributedString(string: "Weekly sport minutes from SparkyFitness\n", attributes: base)
        credits.append(NSAttributedString(string: "github.com/tamling/SportMinutes",
                                          attributes: base.merging([.link: URL(string: "https://github.com/tamling/SportMinutes")!]) { $1 }))
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    @objc private func openSettings() { showSettings() }
    private func showSettings(tab: Int = 0) { show("SportMinutes Settings", SettingsView(model: model, tab: model.configured ? tab : 1)) }
    private func showExport() { show("Export", ExportView(model: model)) }

    private func show<V: View>(_ title: String, _ view: V) {
        panel.close()
        let window = windows[title] ?? {
            let w = NSWindow(contentViewController: NSHostingController(rootView: view))
            w.title = title
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            windows[title] = w
            return w
        }()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
