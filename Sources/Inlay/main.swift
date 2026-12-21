import AppKit
import Carbon.HIToolbox
import SwiftTerm

// MARK: - Terminal

/// Quotes a path for the shell. Nil if it has control characters, which the terminal would act on.
func shellQuoted(_ path: String) -> String? {
    if path.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) { return nil }
    return "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

/// Types the paths of dropped files at the prompt.
final class DropTerminalView: LocalProcessTerminalView {
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        // Holding control can limit the source to linking, so take whatever it offers.
        let offered = sender.draggingSourceOperationMask
        return [.copy, .link, .generic].first { offered.contains($0) } ?? []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
        let paths = urls.compactMap { shellQuoted($0.path) }
        guard !paths.isEmpty else { return false }
        send(txt: paths.joined(separator: " ") + " ")
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKey()
        return true
    }
}

/// Runs the login shell and restarts it whenever it exits.
@MainActor
final class ShellTerminal: NSObject, LocalProcessTerminalViewDelegate {
    let view = DropTerminalView(frame: .zero)
    var onSizeChange: (_ columns: Int, _ rows: Int) -> Void = { _, _ in }

    override init() {
        super.init()
        applyFont()
        view.nativeForegroundColor = NSColor(white: 0.92, alpha: 1)
        // The panel behind paints the tint.
        view.nativeBackgroundColor = NSColor.black.withAlphaComponent(0)
        view.processDelegate = self
        view.registerForDraggedTypes([.fileURL])
    }

    func start() {
        let shell = Settings.shell.isEmpty ? Self.loginShell() : Settings.shell
        var args = ["-l"]
        if !Settings.command.isEmpty {
            // Interactive so aliases work. Ends in a shell so a bad command can't restart forever.
            args += ["-i", "-c", "\(Settings.command)\nexec \(shell) -l"]
        } else if Settings.useTmux {
            args += ["-c", "command -v tmux >/dev/null 2>&1 && exec tmux new-session -A -s \(shellQuoted(Settings.tmuxSession) ?? "inlay") || exec \(shell) -l"]
        }
        // launchd starts agents in /, so set the directory explicitly.
        view.startProcess(executable: shell, args: args, currentDirectory: NSHomeDirectory())
    }

    func applyFont() {
        view.font = .monospacedSystemFont(ofSize: Settings.fontSize, weight: .regular)
    }

    /// Hangs up the running shell. `processTerminated` then starts the new one.
    func restart() {
        // Interactive shells ignore SIGTERM, which is what view.terminate() sends.
        let pid = view.process.shellPid
        if pid > 0 { kill(pid, SIGHUP) }
    }

    /// Size in points that fits this many columns and rows.
    func preferredSize(columns: Int, rows: Int) -> NSSize {
        view.resize(cols: columns, rows: rows)
        return view.getOptimalFrameSize().size
    }

    // launchd may not set $SHELL, so ask the user database.
    static func loginShell() -> String {
        guard let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell else { return "/bin/zsh" }
        return String(cString: shell)
    }

    private func restartSoon(_ reason: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.view.feed(text: "\r\n[\(reason), restarting]\r\n")
            self?.start()
        }
    }

    func processTerminated(source: TerminalView, exitCode: Int32?) { restartSoon("shell exited") }
    func processFailedToStart(source: TerminalView, error: LocalProcessError) { restartSoon("shell failed to start") }
    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) { onSizeChange(newCols, newRows) }
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
}

// MARK: - Panel

extension NSRect {
    /// This rect at a new size, with one corner staying put.
    func resized(to size: NSSize, keeping corner: Corner) -> NSRect {
        NSRect(x: corner.isLeft ? minX : maxX - size.width, y: corner.isTop ? maxY - size.height : minY,
               width: size.width, height: size.height)
    }
}

/// The handle for resizing, shown while the window is in front. Sits opposite the screen corner.
final class ResizeGrip: NSView {
    static let size: CGFloat = 26
    var onResizeEnd: () -> Void = {}
    var color = NSColor.controlAccentColor
    /// The screen corner the window is pinned to, which stays put while dragging.
    var anchor = Corner.topLeft {
        didSet {
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
        }
    }
    private var offset = NSSize.zero

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath()
        // Drawn for the bottom right, then flipped to wherever the grip is.
        for inset in [8, 14, 20] as [CGFloat] {
            path.move(to: NSPoint(x: bounds.maxX - inset, y: 4))
            path.line(to: NSPoint(x: bounds.maxX - 4, y: inset))
        }
        var flip = AffineTransform.identity
        if !anchor.isLeft { flip.translate(x: bounds.width, y: 0); flip.scale(x: -1, y: 1) }
        if !anchor.isTop { flip.translate(x: 0, y: bounds.height); flip.scale(x: 1, y: -1) }
        path.transform(using: flip)
        path.lineWidth = 2.5
        path.lineCapStyle = .round
        color.setStroke()
        path.stroke()
    }

    override func resetCursorRects() {
        if #available(macOS 15.0, *) {
            let position: NSCursor.FrameResizePosition = anchor.isTop
                ? (anchor.isLeft ? .bottomRight : .bottomLeft)
                : (anchor.isLeft ? .topRight : .topLeft)
            addCursorRect(bounds, cursor: .frameResize(position: position, directions: .all))
        } else {
            addCursorRect(bounds, cursor: .crosshair)
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let frame = window?.frame else { return }
        let size = size(to: NSEvent.mouseLocation, in: frame)
        offset = NSSize(width: frame.width - size.width, height: frame.height - size.height)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        var size = size(to: NSEvent.mouseLocation, in: window.frame)
        size.width = max(size.width + offset.width, window.minSize.width)
        size.height = max(size.height + offset.height, window.minSize.height)
        window.setFrame(window.frame.resized(to: size, keeping: anchor), display: true)
    }

    /// Size of a rect from the anchored corner to this point.
    private func size(to point: NSPoint, in frame: NSRect) -> NSSize {
        NSSize(width: anchor.isLeft ? point.x - frame.minX : frame.maxX - point.x,
               height: anchor.isTop ? frame.maxY - point.y : point.y - frame.minY)
    }

    override func mouseUp(with event: NSEvent) { onResizeEnd() }
}

/// Shows the size and which one you're editing, while the window is in front.
final class SizeBar: NSView {
    var onPick: (_ background: Bool) -> Void = { _ in }
    private let label = NSTextField(labelWithString: "")
    private let picker = NSSegmentedControl(labels: ["Default", "Expanded"], trackingMode: .selectOne, target: nil, action: nil)

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.7).cgColor
        layer?.cornerRadius = 6
        label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        label.textColor = .white
        picker.controlSize = .small
        picker.target = self
        picker.action = #selector(picked)
        let stack = NSStackView(views: [label, picker])
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 4)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(columns: Int, rows: Int, background: Bool) {
        label.stringValue = "\(columns) x \(rows)"
        picker.selectedSegment = background ? 0 : 1
        picker.selectedSegmentBezelColor = background ? .systemOrange : .controlAccentColor
    }

    @objc private func picked() { onPick(picker.selectedSegment == 0) }
}

final class DeskWindow: NSWindow {
    let grip = ResizeGrip()
    let sizeBar = SizeBar()
    private var padding: [NSLayoutConstraint] = []
    private var gripPosition: [NSLayoutConstraint] = []

    // One above Finder's icon window, which would otherwise swallow clicks.
    static let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

    // Borderless windows refuse focus by default.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    init(content: NSView) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 800, height: 400), styleMask: [.borderless, .resizable], backing: .buffered, defer: false)
        level = Self.desktopLevel
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
        // In the background the desktop gets the mouse, so icons underneath stay usable.
        ignoresMouseEvents = true
        let root = NSView()
        root.wantsLayer = true
        content.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(content)
        padding = [
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            content.topAnchor.constraint(equalTo: root.topAnchor),
            root.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ]
        NSLayoutConstraint.activate(padding)
        contentView = root
        applyLook()
        minSize = NSSize(width: 300, height: 150)
        addGrip()
        showResizeControls(false)
    }

    private func addGrip() {
        guard let root = contentView else { return }
        grip.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(grip)
        NSLayoutConstraint.activate([
            grip.widthAnchor.constraint(equalToConstant: ResizeGrip.size),
            grip.heightAnchor.constraint(equalToConstant: ResizeGrip.size),
        ])
        sizeBar.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(sizeBar)
        placeGrip()
    }

    /// Puts the grip in the corner that faces the middle of the screen, and the size bar along that edge.
    private func placeGrip() {
        guard let root = contentView else { return }
        let corner = Settings.corner
        let barSide = switch corner {
        case .topLeft, .bottomLeft: sizeBar.trailingAnchor.constraint(equalTo: grip.leadingAnchor, constant: -4)
        case .topRight: sizeBar.leadingAnchor.constraint(equalTo: grip.trailingAnchor, constant: 4)
        // Next to the grip it would cover the prompt.
        case .bottomRight: sizeBar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -6)
        }
        NSLayoutConstraint.deactivate(gripPosition)
        gripPosition = [
            corner.isLeft
                ? grip.trailingAnchor.constraint(equalTo: root.trailingAnchor)
                : grip.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            corner.isTop
                ? grip.bottomAnchor.constraint(equalTo: root.bottomAnchor)
                : grip.topAnchor.constraint(equalTo: root.topAnchor),
            barSide,
            corner.isTop
                ? sizeBar.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -6)
                : sizeBar.topAnchor.constraint(equalTo: root.topAnchor, constant: 6),
        ]
        NSLayoutConstraint.activate(gripPosition)
        grip.anchor = corner
    }

    /// Border, grip, and size bar while in front. Orange means you're editing the background size.
    func showResizeControls(_ visible: Bool, background: Bool = false) {
        grip.isHidden = !visible
        sizeBar.isHidden = !visible
        grip.color = background ? .systemOrange : .controlAccentColor
        grip.needsDisplay = true
        contentView?.layer?.borderColor = grip.color.cgColor
        contentView?.layer?.borderWidth = visible ? 2 : 0
    }

    /// Background tint and padding.
    func applyLook() {
        contentView?.layer?.backgroundColor = NSColor.black.withAlphaComponent(Settings.backgroundOpacity).cgColor
        for constraint in padding { constraint.constant = Settings.padding }
    }

    /// Pins the window to the chosen corner and display, clear of the menu bar and Dock.
    func fitToScreen(content: NSSize) {
        guard let visible = Settings.screen?.visibleFrame else { return }
        let width = min(content.width.rounded(.up) + 2 * Settings.padding, visible.width)
        let height = min(content.height.rounded(.up) + 2 * Settings.padding, visible.height)
        if grip.anchor != Settings.corner { placeGrip() }
        setFrame(visible.resized(to: NSSize(width: width, height: height), keeping: Settings.corner), display: true)
    }

    /// True if the point is on this window and no normal window covers it.
    func isExposed(at point: NSPoint) -> Bool {
        guard frame.contains(point) else { return false }
        let top = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(top)) as? [[String: Any]]
        guard let layer = info?.first?[kCGWindowLayer as String] as? Int else { return false }
        return layer <= Self.desktopLevel.rawValue
    }
}

// MARK: - App

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let terminal = ShellTerminal()
    private lazy var window = DeskWindow(content: terminal.view)
    private let menuBar = MenuBar()
    private var raised = false
    /// While in front, show and edit the background size instead.
    private var sizingBackground = false
    private var previousApp: NSRunningApplication?
    private var hotKey: EventHotKeyRef?
    private var mouseDownAt = NSPoint.zero

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Agent.handOffToLaunchd() { exit(0) }
        Agent.restartWhenUpgraded()
        menuBar.install()
        window.delegate = self
        // Measure after the window exists, since cell size depends on its screen's scale.
        fitWindow()
        window.orderFrontRegardless()
        window.makeFirstResponder(terminal.view)
        // Lay out first so the shell starts with the real column count.
        window.layoutIfNeeded()
        terminal.start()
        installHotKeyHandler()
        applyHotKey()
        watchDesktopMouse()

        window.grip.onResizeEnd = { [weak self] in self?.saveDraggedSize() }
        window.sizeBar.onPick = { [weak self] background in self?.editSize(background: background) }
        terminal.onSizeChange = { [weak self] columns, rows in
            guard let self else { return }
            self.window.sizeBar.show(columns: columns, rows: rows, background: self.sizingBackground)
        }
        menuBar.onHotKeyChange = { [weak self] in self?.applyHotKey() }
        // In place, without the hotkey or triple click, you're looking at the background size.
        menuBar.isSizingBackground = { [weak self] in self.map { !$0.raised || $0.sizingBackground } ?? true }
        menuBar.onSizingChange = { [weak self] background in self?.editSize(background: background) }
        menuBar.onSizePicked = { [weak self] columns, rows in
            guard let self else { return }
            Settings.setSize((columns, rows), background: !self.raised || self.sizingBackground)
            self.fitWindow()
        }
        menuBar.onPlacementChange = { [weak self] in self?.fitWindow() }
        menuBar.onAppearanceChange = { [weak self] in self?.applyAppearance() }
        menuBar.onCommandChange = { [weak self] in self?.terminal.restart() }
        menuBar.onSendBack = { [weak self] in self?.lower(restoreFocus: true) }
    }

    private func applyAppearance() {
        terminal.applyFont()
        window.applyLook()
        fitWindow()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) { fitWindow() }

    /// Cells measure differently at another display's scale. Waits for the terminal to remeasure first.
    func windowDidChangeBackingProperties(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.fitWindow() }
    }

    private func fitWindow() {
        let size = raised && !sizingBackground ? Settings.frontSize : (columns: Settings.columns, rows: Settings.rows)
        window.fitToScreen(content: terminal.preferredSize(columns: size.columns, rows: size.rows))
        let shown = terminal.view.terminalDimensions
        window.sizeBar.show(columns: shown.cols, rows: shown.rows, background: sizingBackground)
    }

    /// Shows the front or background size, so dragging and the Size menu change that one.
    private func editSize(background: Bool) {
        if !raised { raise() }
        sizingBackground = background
        window.showResizeControls(true, background: background)
        fitWindow()
    }

    func windowDidEndLiveResize(_ notification: Notification) { saveDraggedSize() }

    private func saveDraggedSize() {
        guard raised else { return }
        let size = terminal.view.terminalDimensions
        Settings.setSize((size.cols, size.rows), background: sizingBackground)
        // Snaps to whole characters and back to the corner.
        fitWindow()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { false }

    // Not windowDidResignKey, since our own menu and dialogs can take key focus too.
    func applicationDidResignActive(_ notification: Notification) {
        // Back to no Dock icon or menu bar.
        NSApp.setActivationPolicy(.accessory)
        if raised { lower(restoreFocus: false) }
    }

    /// The window ignores the mouse in the background, so clicks on it are spotted here.
    /// Global monitors only see other apps' events, so the raised terminal is unaffected.
    private func watchDesktopMouse() {
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            self?.desktopMouse(event)
        }
    }

    private func desktopMouse(_ event: NSEvent) {
        let point = NSEvent.mouseLocation
        switch event.type {
        case .leftMouseDown:
            mouseDownAt = point
        case .leftMouseDragged:
            // Holding control drops the file into the terminal instead of the desktop.
            window.ignoresMouseEvents = !NSEvent.modifierFlags.contains(.control)
        default:
            // Wait for a drop to be delivered before ignoring the mouse again.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self else { return }
                self.window.ignoresMouseEvents = !self.raised
            }
            let moved = hypot(point.x - mouseDownAt.x, point.y - mouseDownAt.y) > 4
            guard !raised, !moved, window.isExposed(at: point) else { return }
            if event.clickCount == 1 { focus() }
            if event.clickCount == 3 { raise() }
        }
    }

    // Carbon hotkeys don't need the Accessibility permission.
    private func installHotKeyHandler() {
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return OSStatus(eventNotHandledErr) }
            let delegate = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { delegate.toggleRaise() }
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    private func applyHotKey() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        guard Settings.hotKeyEnabled else { return }
        let id = EventHotKeyID(signature: 0x494E_4C59, id: 1)  // 'INLY'
        let status = RegisterEventHotKey(
            UInt32(kVK_Space), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr { NSLog("Inlay: hotkey registration failed (%d)", status) }
    }

    private func toggleRaise() {
        if raised { lower(restoreFocus: true) } else { raise() }
    }

    private func raise() {
        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front == NSRunningApplication.current ? nil : front
        raised = true
        window.level = .floating
        fitWindow()
        window.showResizeControls(true)
        window.ignoresMouseEvents = false
        window.orderFront(nil)
        focus()
    }

    /// Takes the keyboard without changing the window's level.
    private func focus() {
        // A regular app gets a menu bar. Switch before activating, or macOS may not show it.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKey()
        window.makeFirstResponder(terminal.view)
    }

    private func lower(restoreFocus: Bool) {
        // Clear first. Giving up focus calls back into applicationDidResignActive.
        raised = false
        sizingBackground = false
        window.level = DeskWindow.desktopLevel
        fitWindow()
        window.showResizeControls(false)
        window.ignoresMouseEvents = true
        if restoreFocus { previousApp?.activate(options: []) }
        previousApp = nil
    }
}

MainActor.assumeIsolated {
    Settings.registerDefaults()
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    // NSApplication holds its delegate weakly.
    withExtendedLifetime(delegate) { app.run() }
}
