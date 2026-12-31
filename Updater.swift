import AppKit
import Sparkle

/// Sparkle updates for the copy of the app in an Applications folder, which carries Teja's Lua in
/// Contents/Resources/teja. Hammerspoon (update.lua) starts it; it exits as soon as the check is done.
@main
enum TejaMain {
    static func main() {
        let arguments = CommandLine.arguments
        if arguments.contains("--update") { Updater.run(interactive: false) }
        if arguments.contains("--check-updates") { Updater.run(interactive: true) }
        // Sparkle relaunches the app after an interactive install, with nothing on stdin to show.
        if arguments.count == 1, isatty(STDIN_FILENO) == 0, stdinIsNull() { exit(0) }
        TejaSettings.main()
    }

    private static func stdinIsNull() -> Bool {
        var input = stat()
        var null = stat()
        return fstat(STDIN_FILENO, &input) == 0 && stat("/dev/null", &null) == 0 && input.st_rdev == null.st_rdev
    }
}

final class Updater: NSObject, NSApplicationDelegate, SPUUpdaterDelegate {
    private let interactive: Bool
    private var updater: SPUUpdater?
    private var driver: SPUStandardUserDriver?

    private init(interactive: Bool) { self.interactive = interactive }

    /// Homebrew and git copies are never touched: their own tools update them.
    private static var isManagedCopy: Bool {
        Bundle.main.bundleURL.deletingLastPathComponent().lastPathComponent == "Applications"
    }

    static func run(interactive: Bool) -> Never {
        guard isManagedCopy else {
            log("this copy does not update itself; run: teja autoupdate on")
            exit(3)
        }
        let delegate = Updater(interactive: interactive)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
        exit(0)
    }

    private static func log(_ message: String) {
        FileHandle.standardError.write(Data("teja update: \(message)\n".utf8))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let driver = SPUStandardUserDriver(hostBundle: .main, delegate: nil)
        let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: self)
        self.driver = driver
        self.updater = updater
        do {
            try updater.start()
        } catch {
            Self.log(error.localizedDescription)
            exit(1)
        }
        if interactive {
            NSApp.activate()
            updater.checkForUpdates()
        } else {
            updater.automaticallyDownloadsUpdates = true
            updater.checkForUpdatesInBackground()
            // A hung download must not leave a hidden process behind.
            DispatchQueue.main.asyncAfter(deadline: .now() + 600) { exit(1) }
        }
    }

    // A silent update is staged: quitting now lets Sparkle's installer replace the bundle, without a relaunch.
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        Self.log("installing \(item.displayVersionString)")
        DispatchQueue.main.async { NSApp.terminate(nil) }
        return false
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        if let error { Self.log(error.localizedDescription) }
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }
}
