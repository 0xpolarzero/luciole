import AppKit
import Darwin

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let coordinator = LucioleCoordinator()
    private var menuController: StatusMenuController?
    private var signalSources: [DispatchSourceSignal] = []
    private var powerOffObserver: NSObjectProtocol?
    private var hasShutDown = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Support one-shot login item registration when launched with --enable-login-item.
        if CommandLine.arguments.contains("--enable-login-item") {
            _ = LaunchAtLogin.setEnabled(true)
        }

        // Prevent duplicate running instances of Luciole.
        if let bundleID = Bundle.main.bundleIdentifier {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            if running.count > 1 {
                NSApp.terminate(nil)
                return
            }
        }

        installSignalHandlers()
        powerOffObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.performSafeShutdown()
            }
        }

        coordinator.start()
        menuController = StatusMenuController(coordinator: coordinator)
    }

    func applicationWillTerminate(_ notification: Notification) {
        performSafeShutdown()
    }

    private func performSafeShutdown() {
        guard !hasShutDown else { return }
        hasShutDown = true
        if let obs = powerOffObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            powerOffObserver = nil
        }
        coordinator.shutdownSynchronously()
    }

    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    self?.performSafeShutdown()
                    NSApp.terminate(nil)
                }
            }
            source.resume()
            signalSources.append(source)
        }
    }
}
