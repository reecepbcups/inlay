import AppKit

/// The corner of the screen Inlay sits in. The raw value is what's saved.
enum Corner: String, CaseIterable {
    case topLeft, topRight, bottomLeft, bottomRight

    var isTop: Bool { self == .topLeft || self == .topRight }
    var isLeft: Bool { self == .topLeft || self == .bottomLeft }
    var title: String { (isTop ? "Top " : "Bottom ") + (isLeft ? "Left" : "Right") }
}

extension NSScreen {
    /// Stays the same across restarts and replugging, unlike the display ID.
    var uuid: String? {
        guard let id = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}

/// Everything you can change from the menu bar. Saved between launches.
enum Settings {
    private static let store = UserDefaults.standard

    static func registerDefaults() {
        store.register(defaults: [
            "columns": 80,
            "rows": 24,
            "fontSize": 13.0,
            "backgroundOpacity": 0.5,
            "padding": 10.0,
            "shell": "",
            "useTmux": true,
            "tmuxSession": "inlay",
            "hotKeyEnabled": true,
            "command": "",
            "corner": Corner.topLeft.rawValue,
            "display": "",
        ])
    }

    static var columns: Int {
        get { max(store.integer(forKey: "columns"), 20) }
        set { store.set(newValue, forKey: "columns") }
    }
    static var rows: Int {
        get { max(store.integer(forKey: "rows"), 5) }
        set { store.set(newValue, forKey: "rows") }
    }
    /// Size while in front. Starts at 150% of the background size.
    static var frontSize: (columns: Int, rows: Int) {
        get {
            let columns = store.integer(forKey: "frontColumns"), rows = store.integer(forKey: "frontRows")
            return columns > 0 && rows > 0 ? (columns, rows) : (Self.columns * 3 / 2, Self.rows * 3 / 2)
        }
        set {
            store.set(newValue.columns, forKey: "frontColumns")
            store.set(newValue.rows, forKey: "frontRows")
        }
    }
    static func size(background: Bool) -> (columns: Int, rows: Int) {
        background ? (columns, rows) : frontSize
    }
    static func setSize(_ size: (columns: Int, rows: Int), background: Bool) {
        if background { (columns, rows) = size } else { frontSize = size }
    }
    static var fontSize: CGFloat {
        get { max(store.double(forKey: "fontSize"), 6) }
        set { store.set(Double(newValue), forKey: "fontSize") }
    }
    static var backgroundOpacity: CGFloat {
        get { store.double(forKey: "backgroundOpacity") }
        set { store.set(Double(newValue), forKey: "backgroundOpacity") }
    }
    static var padding: CGFloat {
        get { max(store.double(forKey: "padding"), 0) }
        set { store.set(Double(newValue), forKey: "padding") }
    }
    /// Path to the shell. Empty means the login shell.
    static var shell: String {
        get { store.string(forKey: "shell") ?? "" }
        set { store.set(newValue, forKey: "shell") }
    }
    /// Only used when tmux is installed and there's no start command.
    static var useTmux: Bool {
        get { store.bool(forKey: "useTmux") }
        set { store.set(newValue, forKey: "useTmux") }
    }
    static var tmuxSession: String {
        get { store.string(forKey: "tmuxSession").flatMap { $0.isEmpty ? nil : $0 } ?? "inlay" }
        set { store.set(newValue, forKey: "tmuxSession") }
    }
    static var hotKeyEnabled: Bool {
        get { store.bool(forKey: "hotKeyEnabled") }
        set { store.set(newValue, forKey: "hotKeyEnabled") }
    }
    /// Runs when the terminal starts. Empty means just the login shell.
    static var command: String {
        get { store.string(forKey: "command") ?? "" }
        set { store.set(newValue, forKey: "command") }
    }
    static var corner: Corner {
        get { store.string(forKey: "corner").flatMap(Corner.init) ?? .topLeft }
        set { store.set(newValue.rawValue, forKey: "corner") }
    }
    /// UUID of the chosen display. Empty means the primary one.
    static var display: String {
        get { store.string(forKey: "display") ?? "" }
        set { store.set(newValue, forKey: "display") }
    }
    /// The chosen display, or the primary one while that's unplugged.
    static var screen: NSScreen? {
        NSScreen.screens.first { $0.uuid == display } ?? NSScreen.screens.first
    }
}

/// A menu item that runs a closure.
private final class ActionItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, checked: Bool, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
        state = checked ? .on : .off
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func run() { handler() }
}

/// The app's real menu bar. macOS only shows it while Inlay is the active app.
@MainActor
final class MenuBar: NSObject, NSMenuDelegate {
    var onAppearanceChange: () -> Void = {}
    var onCommandChange: () -> Void = {}
    var onSendBack: () -> Void = {}
    var onHotKeyChange: () -> Void = {}
    var onSizingChange: (_ background: Bool) -> Void = { _ in }
    var onPlacementChange: () -> Void = {}
    var onSizePicked: (_ columns: Int, _ rows: Int) -> Void = { _, _ in }
    /// True when size changes go to the background size.
    var isSizingBackground: () -> Bool = { false }

    private let app = NSMenu(title: "Inlay")

    private let view = NSMenu(title: "View")
    private let shell = NSMenu(title: "Shell")

    func install() {
        // No Cmd-Q or Cmd-W, so it can't be closed by accident.
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        app.delegate = self
        view.delegate = self
        shell.delegate = self
        let main = NSMenu()
        for menu in [app, edit, view, shell] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        NSApp.mainMenu = main
    }

    // Rebuilt on every open so the checkmarks are current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if menu === app {
            menu.addItem(ActionItem("About Inlay", checked: false) { NSApp.orderFrontStandardAboutPanel(nil) })
            menu.addItem(ActionItem("Source Code", checked: false) {
                NSWorkspace.shared.open(URL(string: "https://github.com/reecepbcups/inlay")!)
            })
            menu.addItem(.separator())
            menu.addItem(ActionItem("Send to Back", checked: false) { [weak self] in self?.onSendBack() })
            menu.addItem(ActionItem("Control-Option-Space Hotkey", checked: Settings.hotKeyEnabled) { [weak self] in
                Settings.hotKeyEnabled.toggle()
                self?.onHotKeyChange()
            })
            menu.addItem(.separator())
            menu.addItem(ActionItem("Quit Inlay", checked: false) { Agent.quit() })
            menu.addItem(ActionItem("Uninstall Inlay...", checked: false) { Agent.uninstall() })
        }
        if menu === view { fillView(menu) }
        if menu === shell { fillShell(menu) }
    }

    private func fillView(_ menu: NSMenu) {
        // Size changes, from here or by dragging, go to whichever one is being edited.
        let background = isSizingBackground()
        menu.addItem(ActionItem("Edit Default Size", checked: background) { [weak self] in self?.onSizingChange(true) })
        menu.addItem(ActionItem("Edit Expanded Size", checked: !background) { [weak self] in self?.onSizingChange(false) })

        let current = Settings.size(background: background)
        let size = submenu(background ? "Default Size" : "Expanded Size", in: menu)
        var presets = [(80, 24), (100, 30), (120, 36), (132, 43), (160, 48)]
        if !presets.contains(where: { $0 == current }) { presets.insert(current, at: 0) }
        for (columns, rows) in presets {
            size.addItem(ActionItem("\(columns) x \(rows)", checked: (columns, rows) == current) { [weak self] in
                self?.onSizePicked(columns, rows)
            })
        }
        menu.addItem(.separator())

        let position = submenu("Position", in: menu)
        for corner in Corner.allCases {
            position.addItem(ActionItem(corner.title, checked: Settings.corner == corner) { [weak self] in
                Settings.corner = corner
                self?.onPlacementChange()
            })
        }

        let display = submenu("Display", in: menu)
        let currentScreen = Settings.screen
        for screen in NSScreen.screens {
            display.addItem(ActionItem(screen.localizedName, checked: screen == currentScreen) { [weak self] in
                Settings.display = screen.uuid ?? ""
                self?.onPlacementChange()
            })
        }
        menu.addItem(.separator())

        let font = submenu("Font Size", in: menu)
        for points in [11, 12, 13, 14, 16, 18] as [CGFloat] {
            font.addItem(ActionItem("\(Int(points))", checked: Settings.fontSize == points) { [weak self] in
                Settings.fontSize = points
                self?.onAppearanceChange()
            })
        }

        let padding = submenu("Padding", in: menu)
        for points in [0, 5, 10, 15, 20] as [CGFloat] {
            padding.addItem(ActionItem("\(Int(points))", checked: Settings.padding == points) { [weak self] in
                Settings.padding = points
                self?.onAppearanceChange()
            })
        }

        let opacity = submenu("Opacity", in: menu)
        for percent in [0, 25, 50, 75, 100] {
            let value = CGFloat(percent) / 100
            opacity.addItem(ActionItem("\(percent)%", checked: Settings.backgroundOpacity == value) { [weak self] in
                Settings.backgroundOpacity = value
                self?.onAppearanceChange()
            })
        }
    }

    private func fillShell(_ menu: NSMenu) {
        // Every change here restarts the terminal, which ends whatever is running in it.
        menu.addItem(withTitle: "Changes restart the terminal", action: nil, keyEquivalent: "").isEnabled = false

        let program = submenu("Shell Program", in: menu)
        program.addItem(ActionItem("Login Shell (\(ShellTerminal.loginShell()))", checked: Settings.shell.isEmpty) { [weak self] in
            self?.change(&Settings.shell, to: "")
        })
        for path in Self.installedShells() {
            program.addItem(ActionItem(path, checked: Settings.shell == path) { [weak self] in
                self?.change(&Settings.shell, to: path)
            })
        }

        let command = Settings.command
        let start = submenu("Start With", in: menu)
        start.addItem(ActionItem("Just the Shell", checked: command.isEmpty) { [weak self] in
            self?.change(&Settings.command, to: "")
        })
        if !command.isEmpty { start.addItem(ActionItem(command, checked: true) {}) }
        start.addItem(ActionItem("Command...", checked: false) { [weak self] in
            guard let value = Self.ask("Start Inlay with a command", "You get a normal shell when the command exits.", Settings.command, "claude") else { return }
            self?.change(&Settings.command, to: value)
        })

        menu.addItem(ActionItem("Use tmux If Installed", checked: Settings.useTmux) { [weak self] in
            self?.change(&Settings.useTmux, to: !Settings.useTmux)
        })
        menu.addItem(ActionItem("tmux Session: \(Settings.tmuxSession)...", checked: false) { [weak self] in
            guard let value = Self.ask("tmux session name", "Inlay attaches to this session, or creates it.", Settings.tmuxSession, "inlay"),
                  !value.isEmpty else { return }
            self?.change(&Settings.tmuxSession, to: value)
        })

        menu.addItem(.separator())
        menu.addItem(ActionItem("Restart Shell", checked: false) { [weak self] in self?.onCommandChange() })
    }

    private func change<T: Equatable>(_ setting: inout T, to value: T) {
        guard setting != value else { return }
        setting = value
        onCommandChange()
    }

    /// Shells macOS allows as login shells, that exist on this Mac.
    private static func installedShells() -> [String] {
        let list = (try? String(contentsOfFile: "/etc/shells", encoding: .utf8)) ?? ""
        return list.split(separator: "\n").map(String.init)
            .filter { $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Asks for one line of text. Nil if cancelled.
    private static func ask(_ title: String, _ detail: String, _ value: String, _ placeholder: String) -> String? {
        let field = NSTextField(string: value)
        field.placeholderString = placeholder
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail + " This restarts the terminal and ends whatever is running in it."
        alert.accessoryView = field
        alert.addButton(withTitle: "Restart")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func submenu(_ title: String, in menu: NSMenu) -> NSMenu {
        let parent = menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
        let child = NSMenu(title: title)
        parent.submenu = child
        return child
    }
}
