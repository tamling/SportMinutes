import AppKit
import SwiftUI

final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }

/// The panel below the menu bar icon. Always stays fully on screen and closes when you click elsewhere.
@MainActor
final class DropPanel: NSObject, NSWindowDelegate {
    private let panel: KeyPanel
    private var anchorX: CGFloat = 0
    private var area = NSRect.zero
    private var closedAt = Date.distantPast

    /// Clicking the icon already takes the focus away and closes the panel, so a moment ago still counts as open.
    var wasOpen: Bool { panel.isVisible || Date().timeIntervalSince(closedAt) < 0.3 }

    init(model: Model, showSettings: @escaping () -> Void, showExport: @escaping () -> Void, showAbout: @escaping () -> Void) {
        let controller = NSHostingController(rootView: PanelView(model: model, showSettings: showSettings, showExport: showExport, showAbout: showAbout)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14)))
        controller.sizingOptions = .preferredContentSize
        panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 480), styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        super.init()
        panel.contentViewController = controller
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
    }

    func open(below point: NSPoint) {
        anchorX = point.x
        area = (NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main)?.visibleFrame ?? .zero
        panel.contentView?.layoutSubtreeIfNeeded()
        if let size = panel.contentView?.fittingSize { panel.setContentSize(size) }
        place()
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        guard panel.isVisible else { return }
        closedAt = Date()
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) { close() }
    func windowDidResize(_ notification: Notification) { place() }

    private func place() {
        let origin = Placement.origin(size: panel.frame.size, anchorX: anchorX, area: area)
        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
    }
}

enum Placement {
    /// Centered below the icon, hanging from the menu bar, moved inwards at the screen edges.
    static func origin(size: CGSize, anchorX: CGFloat, area: CGRect) -> CGPoint {
        let margin: CGFloat = 8
        let x = min(max(anchorX - size.width / 2, area.minX + margin), area.maxX - size.width - margin)
        return CGPoint(x: x.rounded(), y: max(area.maxY - size.height - 4, area.minY + margin).rounded())
    }
}
