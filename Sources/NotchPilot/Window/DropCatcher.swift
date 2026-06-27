import AppKit

/// A small, transparent, always-present window pinned over the collapsed pill (the physical notch PLUS
/// the two widened side zones that show the quota dots) that RECEIVES clicks and file drags. The main
/// notch panel is click-through while collapsed (otherwise a full-size non-click-through window would
/// block the whole screen region it covers — `hitTest` returning nil does NOT pass clicks through to
/// other apps, only `ignoresMouseEvents` does). A click-through window can't receive clicks/drags, so
/// this small window does instead. It spans only the visible pill (which is opaque anyway), so a click
/// ANYWHERE on the pill opens the panel; on a committed drop it hands the file URLs to `onDrop`.
@MainActor
final class DropCatcher {

    private let panel: NSPanel
    private let sideZone: CGFloat

    init(layout: NotchGeometry.Layout, sideZone: CGFloat, onClick: @escaping () -> Void, onDrop: @escaping ([URL]) -> Void) {
        self.sideZone = sideZone
        panel = NSPanel(contentRect: Self.frame(for: layout, sideZone: sideZone),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        // Above the main notch panel (statusBar+8) so a drag over the notch always reaches here, but
        // far below the screen-saver band (≥1000) which macOS excludes from drag-and-drop resolution.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 16)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = false   // MUST receive events to be a drag destination

        let view = DropCatcherView()
        view.onClick = onClick
        view.onDrop = onDrop
        panel.contentView = view
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func screensChanged() {
        let f = Self.frame(for: NotchGeometry.resolve(), sideZone: sideZone)
        guard f != panel.frame else { return }
        panel.setFrame(f, display: true)
    }

    private static func frame(for layout: NotchGeometry.Layout, sideZone: CGFloat) -> NSRect {
        // Cover the FULL collapsed pill (physical notch + the two widened side zones that show the quota
        // dots) so a click anywhere on the visible pill — not just the cutout — opens the panel, and the
        // whole pill is a file-drop target. Height stays at the notch height so it never blocks clicks in
        // the strip just BELOW the collapsed pill.
        let w = max(layout.notchWidth, 180) + sideZone * 2
        let h = layout.notchHeight
        return NSRect(x: layout.centerX - w / 2, y: layout.topY - h, width: w, height: h)
    }
}

/// Plain AppKit drag destination — registering a NON-SwiftUI `NSView` for dragged types is reliable,
/// unlike `registerForDraggedTypes` on an `NSHostingView` (which SwiftUI overwrites/clears).
private final class DropCatcherView: NSView {
    var onDrop: (([URL]) -> Void)?
    var onClick: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    // Clicking the notch opens the panel (the collapsed/expanded panel is click-through, so it can't
    // catch the click itself). acceptsFirstMouse so the very first click works even when not active.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick?() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { hasFiles(sender) ? .copy : [] }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { hasFiles(sender) ? .copy : [] }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { hasFiles(sender) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = (sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        guard !urls.isEmpty else { return false }
        onDrop?(urls)
        return true
    }

    private func hasFiles(_ sender: NSDraggingInfo) -> Bool {
        sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self],
                                                options: [.urlReadingFileURLsOnly: true])
    }
}
