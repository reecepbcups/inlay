import AppKit
import Carbon.HIToolbox
import SwiftTerm

enum Config {
    static let columns = 80
    static let rows = 24
    static let backgroundOpacity: CGFloat = 0.5  // 0 = invisible, 1 = solid
    static let useBlur = false
    static let fontSize: CGFloat = 13
    static let padding: CGFloat = 10
    static let shell: String? = nil  // nil = login shell
    static let useTmux = true  // ignored when tmux isn't installed
    static let tmuxSession = "inlay"
    static let hotKeyEnabled = true  // ctrl+opt+space
}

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

    override init() {
        super.init()
        view.font = .monospacedSystemFont(ofSize: Config.fontSize, weight: .regular)
        view.nativeForegroundColor = NSColor(white: 0.92, alpha: 1)
        // The panel behind paints the tint.
        view.nativeBackgroundColor = NSColor.black.withAlphaComponent(0)
        view.processDelegate = self
        view.registerForDraggedTypes([.fileURL])
    }

    func start() {
        let shell = Config.shell ?? Self.loginShell()
        var args = ["-l"]
        if Config.useTmux {
            args += ["-c", "command -v tmux >/dev/null 2>&1 && exec tmux new-session -A -s \(Config.tmuxSession) || exec \(shell) -l"]
        }
        // launchd starts agents in /, so set the directory explicitly.
        view.startProcess(executable: shell, args: args, currentDirectory: NSHomeDirectory())
    }

    /// Size in points that fits the configured columns and rows.
    func preferredSize() -> NSSize {
        view.resize(cols: Config.columns, rows: Config.rows)
        return view.getOptimalFrameSize().size
    }

    // launchd may not set $SHELL, so ask the user database.
    private static func loginShell() -> String {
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
    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
}

// MARK: - Panel

final class DeskWindow: NSWindow {
    // One above Finder's icon window, which would otherwise swallow clicks.
    static let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

    // Borderless windows refuse focus by default.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    init(content: NSView) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 800, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        level = Self.desktopLevel
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
        // In the background the desktop gets the mouse, so icons underneath stay usable.
        ignoresMouseEvents = true
        contentView = Self.container(around: content)
    }

    /// Pins the window to the top left of the primary screen, below the menu bar.
    func fitToScreen(content: NSSize) {
        guard let visible = NSScreen.screens.first?.visibleFrame else { return }
        let width = min(content.width.rounded(.up) + 2 * Config.padding, visible.width)
        let height = min(content.height.rounded(.up) + 2 * Config.padding, visible.height)
        setFrame(NSRect(x: visible.minX, y: visible.maxY - height, width: width, height: height), display: true)
    }

    /// True if the point is on this window and no normal window covers it.
    func isExposed(at point: NSPoint) -> Bool {
        guard frame.contains(point) else { return false }
        let top = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(top)) as? [[String: Any]]
        guard let layer = info?.first?[kCGWindowLayer as String] as? Int else { return false }
        return layer <= Self.desktopLevel.rawValue
    }

    private static func container(around content: NSView) -> NSView {
        let root: NSView
        if Config.useBlur {
            let blur = NSVisualEffectView()
            blur.material = .hudWindow
            blur.blendingMode = .behindWindow
            blur.state = .active
            root = blur
        } else {
            root = NSView()
        }
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.black.withAlphaComponent(Config.backgroundOpacity).cgColor

        content.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Config.padding),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -Config.padding),
            content.topAnchor.constraint(equalTo: root.topAnchor, constant: Config.padding),
            content.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -Config.padding),
        ])
        return root
    }
}

// MARK: - App

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let terminal = ShellTerminal()
    private lazy var window = DeskWindow(content: terminal.view)
    private var raised = false
    private var previousApp: NSRunningApplication?
    private var hotKey: EventHotKeyRef?
    private var mouseDownAt = NSPoint.zero

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        window.delegate = self
        // Measure after the window exists, since cell size depends on its screen's scale.
        window.fitToScreen(content: terminal.preferredSize())
        window.orderFrontRegardless()
        window.makeFirstResponder(terminal.view)
        // Lay out first so the shell starts with the real column count.
        window.layoutIfNeeded()
        terminal.start()
        if Config.hotKeyEnabled { registerHotKey() }
        watchDesktopMouse()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        window.fitToScreen(content: terminal.preferredSize())
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { false }

    func windowDidResignKey(_ notification: Notification) {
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

    // Never shown, but it routes the shortcuts. No Quit or Close on purpose.
    private func installMenu() {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let item = NSMenuItem()
        item.submenu = edit
        let main = NSMenu()
        main.addItem(item)
        NSApp.mainMenu = main
    }

    // Carbon hotkeys don't need the Accessibility permission.
    private func registerHotKey() {
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return OSStatus(eventNotHandledErr) }
            let delegate = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { delegate.toggleRaise() }
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), nil)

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
        window.ignoresMouseEvents = false
        window.orderFront(nil)
        focus()
    }

    /// Takes the keyboard without changing the window's level.
    private func focus() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKey()
        window.makeFirstResponder(terminal.view)
    }

    private func lower(restoreFocus: Bool) {
        // Clear first. Giving up focus calls back into windowDidResignKey.
        raised = false
        window.level = DeskWindow.desktopLevel
        window.ignoresMouseEvents = true
        if restoreFocus { previousApp?.activate(options: []) }
        previousApp = nil
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    // NSApplication holds its delegate weakly.
    withExtendedLifetime(delegate) { app.run() }
}
