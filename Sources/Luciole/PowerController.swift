import Foundation
import LucioleCore

/// Executes privileged power transitions via the hardened root-owned helper
/// `/usr/local/libexec/luciole-power-helper` using passwordless restricted sudoers.
/// All power mutations are serialized on a dedicated background queue to guarantee
/// strict ordering (e.g. `sleep enable` always finishes before `pmset sleepnow`).
final class PowerController: @unchecked Sendable {
    static let helperPath = "/usr/local/libexec/luciole-power-helper"
    private let queue = DispatchQueue(label: "com.polarzero.luciole.power", qos: .userInitiated)

    private typealias LockScreenFn = @convention(c) () -> Void
    private let lockScreenFn: LockScreenFn?

    init() {
        let path = "/System/Library/PrivateFrameworks/login.framework/Versions/Current/login"
        if let handle = dlopen(path, RTLD_NOW),
           let sym = dlsym(handle, "SACLockScreenImmediate") {
            self.lockScreenFn = unsafeBitCast(sym, to: LockScreenFn.self)
        } else {
            self.lockScreenFn = nil
        }
    }

    func isHelperConfigured() -> Bool {
        guard FileManager.default.isExecutableFile(atPath: Self.helperPath) else {
            return false
        }
        let status = runProcess("/usr/bin/sudo", arguments: ["-n", "-l", Self.helperPath, "sleep", "enable"])
        return status == 0
    }

    func setSleepDisabled(_ disabled: Bool, synchronous: Bool = false) {
        let arg = disabled ? "disable" : "enable"
        let work: @Sendable () -> Void = {
            _ = self.runProcess("/usr/bin/sudo", arguments: ["-n", Self.helperPath, "sleep", arg])
        }
        if synchronous {
            queue.sync(execute: work)
        } else {
            queue.async(execute: work)
        }
    }

    func setBatteryPowerMode(_ mode: Int, synchronous: Bool = false) {
        guard (0...2).contains(mode) else { return }
        let value = String(mode)
        let work: @Sendable () -> Void = {
            _ = self.runProcess("/usr/bin/sudo", arguments: ["-n", Self.helperPath, "battery-mode", value])
        }
        if synchronous {
            queue.sync(execute: work)
        } else {
            queue.async(execute: work)
        }
    }

    /// Waits for any queued `sleep enable` to land, confirms the lid is still closed,
    /// and invokes `pmset sleepnow` so the Mac never lingers awake in a bag.
    func forceSleepIfLidClosed() {
        queue.async {
            // Brief settle time for powerd after SleepDisabled transitions 1 -> 0.
            Thread.sleep(forTimeInterval: 0.15)
            guard SystemMonitor.readClamshellClosed() else { return }
            _ = self.runProcess("/usr/bin/pmset", arguments: ["sleepnow"])
        }
    }

    func lockScreenImmediately() {
        if let lockScreenFn {
            lockScreenFn()
        } else {
            queue.async {
                _ = self.runProcess("/usr/bin/pmset", arguments: ["displaysleepnow"])
            }
        }
    }

    /// Reads the current battery `powermode` (`0` Automatic, `1` Low Power, `2` High Power)
    /// directly from `pmset -g custom`.
    func readCurrentBatteryPowerMode() -> Int {
        let output = runProcessOutput("/usr/bin/pmset", arguments: ["-g", "custom"]) ?? ""
        var inBatterySection = false
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line == "Battery Power:" {
                inBatterySection = true
                continue
            }
            if line.hasSuffix(":") {
                inBatterySection = false
                continue
            }
            if inBatterySection {
                let parts = line.split(whereSeparator: \.isWhitespace)
                if parts.count >= 2 && parts[0] == "powermode",
                   let value = Int(parts[1]),
                   (0...2).contains(value) {
                    return value
                }
            }
        }
        return 0
    }

    @discardableResult
    private func runProcess(_ executable: String, arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        } catch {
            return -1
        }
    }

    private func runProcessOutput(_ executable: String, arguments: [String]) -> String? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }
}
