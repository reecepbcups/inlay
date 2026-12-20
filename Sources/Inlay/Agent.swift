import AppKit

/// Start at login, quit, and uninstall. launchd keeps Inlay running, so these all go through it.
@MainActor
enum Agent {
    static let label = "sh.reece.inlay"
    // Homebrew 7 uses the first, older versions the second.
    private static let homebrewLabels = ["sh.brew.inlay", "homebrew.mxcl.inlay"]
    private static let plist = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    private static var domain: String { "gui/\(getuid())" }

    /// The launchd job running this process, if launchd or `brew services` started it.
    private static var runningLabel: String? {
        let name = ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"]
        return ([label] + homebrewLabels).first { $0 == name }
    }

    private static var isHomebrew: Bool {
        // Brew runs it through an /opt/homebrew/opt symlink into the Cellar.
        homebrewLabels.contains(runningLabel ?? "") || Bundle.main.bundleURL.resolvingSymlinksInPath().path.contains("/Cellar/")
    }

    /// Opened by hand, like from a download: hands Inlay over to launchd so it starts at login
    /// and comes back if it crashes. Returns true if this copy should exit.
    static func handOffToLaunchd() -> Bool {
        let app = Bundle.main.bundleURL
        // Dev builds and launchd or brew managed copies just run.
        guard app.pathExtension == "app", runningLabel == nil, !isHomebrew else { return false }

        // A quarantined download runs from a random read-only copy, which would break next time.
        let path = app.path
        guard path.contains("/Applications/"), !path.contains("/AppTranslocation/") else {
            let alert = NSAlert()
            alert.messageText = "Move Inlay to Applications"
            alert.informativeText = "Drag Inlay into your Applications folder, then open it from there."
            alert.runModal()
            return true
        }

        let job: [String: Any] = [
            "Label": label,
            "ProgramArguments": [Bundle.main.executablePath ?? path + "/Contents/MacOS/Inlay"],
            "RunAtLoad": true,
            "KeepAlive": true,
            "ProcessType": "Interactive",
            "LimitLoadToSessionType": "Aqua",
        ]
        let current = NSDictionary(contentsOf: plist)
        let data = try? PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0)
        // Compared as values, since install.sh writes the same thing formatted differently.
        if let data, current != job as NSDictionary {
            // Points at an older copy, or isn't there yet. Restarting is fine since that copy is outdated.
            launchctl("bootout", "\(domain)/\(label)")
            try? FileManager.default.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: plist)
        }
        // Fails if it's already loaded, and then kickstart starts it if it isn't running.
        if !launchctl("bootstrap", domain, plist.path) {
            launchctl("kickstart", "\(domain)/\(label)")
        }
        return true
    }

    static func quit() {
        let alert = NSAlert()
        alert.messageText = "Quit Inlay?"
        alert.informativeText = "Anything running in it stops. It comes back at your next login."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        stop()
    }

    static func uninstall() {
        if isHomebrew {
            let command = "brew services stop inlay && brew uninstall inlay"
            let alert = NSAlert()
            alert.messageText = "Inlay was installed with Homebrew"
            alert.informativeText = "Run this in a terminal to uninstall it:\n\n\(command)"
            alert.addButton(withTitle: "Copy Command")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
            }
            return
        }

        let alert = NSAlert()
        alert.messageText = "Uninstall Inlay?"
        alert.informativeText = "This stops Inlay, removes it from login, moves the app to the Trash, and deletes its settings."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Uninstall")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        try? FileManager.default.removeItem(at: plist)
        UserDefaults.standard.removePersistentDomain(forName: label)
        if Bundle.main.bundleURL.pathExtension == "app" {
            try? FileManager.default.trashItem(at: Bundle.main.bundleURL, resultingItemURL: nil)
        }
        stop()
    }

    /// Unloading the launchd job also ends this process. Otherwise launchd would restart it.
    private static func stop() {
        if let runningLabel { launchctl("bootout", "\(domain)/\(runningLabel)") }
        NSApp.terminate(nil)
    }

    @discardableResult
    private static func launchctl(_ arguments: String...) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}
