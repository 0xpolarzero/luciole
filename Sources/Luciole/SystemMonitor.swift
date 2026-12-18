import Foundation
import IOKit
import IOKit.ps
import CoreGraphics
import AppKit
import LucioleCore

/// Event-driven macOS hardware monitor (0% CPU at idle — zero polling timers).
/// Wakes only on kernel/IOKit power source, lid clamshell, thermal state, and wake notifications.
@MainActor
final class SystemMonitor {
    var onSnapshotChange: ((PowerSnapshot) -> Void)?

    private var lastSnapshot: PowerSnapshot?
    private var powerSourceRunLoopSource: CFRunLoopSource?
    private var ioNotifyPort: IONotificationPortRef?
    private var clamshellNotification: io_object_t = 0
    private var rootDomainService: io_service_t = 0
    private var thermalObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var screenObserver: NSObjectProtocol?

    func start() -> PowerSnapshot {
        let initial = readCurrentSnapshot()
        lastSnapshot = initial

        registerPowerSourceNotifications()
        registerClamshellNotifications()
        registerThermalNotifications()
        registerWorkspaceNotifications()

        return initial
    }

    func stop() {
        if let src = powerSourceRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
            powerSourceRunLoopSource = nil
        }
        if clamshellNotification != 0 {
            IOObjectRelease(clamshellNotification)
            clamshellNotification = 0
        }
        if rootDomainService != 0 {
            IOObjectRelease(rootDomainService)
            rootDomainService = 0
        }
        if let port = ioNotifyPort {
            IONotificationPortDestroy(port)
            ioNotifyPort = nil
        }
        if let obs = thermalObserver {
            NotificationCenter.default.removeObserver(obs)
            thermalObserver = nil
        }
        if let obs = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            wakeObserver = nil
        }
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
            screenObserver = nil
        }
    }

    func refreshNow() {
        let current = readCurrentSnapshot()
        if current != lastSnapshot {
            lastSnapshot = current
            onSnapshotChange?(current)
        }
    }

    func readCurrentSnapshot() -> PowerSnapshot {
        let (powerSource, batteryPercent, isCharging) = Self.readPowerSourceInfo()
        let isLidClosed = Self.readClamshellClosed(service: rootDomainService)
        let hasExternalDisplay = Self.readHasExternalDisplay()
        let thermalLevel = Self.mapThermalState(ProcessInfo.processInfo.thermalState)

        return PowerSnapshot(
            powerSource: powerSource,
            batteryPercent: batteryPercent,
            isCharging: isCharging,
            isLidClosed: isLidClosed,
            hasExternalDisplay: hasExternalDisplay,
            thermalLevel: thermalLevel
        )
    }

    // MARK: - Event Registration

    private func registerPowerSourceNotifications() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { ctx in
            guard let ctx else { return }
            let monitor = Unmanaged<SystemMonitor>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated {
                monitor.refreshNow()
            }
        }
        if let runLoopSource = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            powerSourceRunLoopSource = runLoopSource
        }
    }

    private func registerClamshellNotifications() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        ioNotifyPort = port

        let runLoopSource = IONotificationPortGetRunLoopSource(port).takeUnretainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)

        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return }
        rootDomainService = service

        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOServiceInterestCallback = { refcon, _, _, _ in
            guard let refcon else { return }
            let monitor = Unmanaged<SystemMonitor>.fromOpaque(refcon).takeUnretainedValue()
            MainActor.assumeIsolated {
                monitor.refreshNow()
            }
        }

        IOServiceAddInterestNotification(
            port,
            service,
            kIOGeneralInterest,
            callback,
            context,
            &clamshellNotification
        )
    }

    private func registerThermalNotifications() {
        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshNow()
            }
        }
    }

    private func registerWorkspaceNotifications() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshNow()
            }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshNow()
            }
        }
    }

    // MARK: - Low-level Readers

    private static func readPowerSourceInfo() -> (PowerSource, Int, Bool) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return (.ac, 100, false)
        }

        let providingSource = IOPSGetProvidingPowerSourceType(blob)?.takeRetainedValue() as String?
        let isAC = (providingSource == kIOPSACPowerValue)

        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            if let type = desc[kIOPSTypeKey] as? String, type == kIOPSInternalBatteryType {
                let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 100
                let maxCap = max(1, desc[kIOPSMaxCapacityKey] as? Int ?? 100)
                let percent = Int((Double(current) / Double(maxCap) * 100.0).rounded())
                let isCharging = desc[kIOPSIsChargingKey] as? Bool ?? false
                let state = desc[kIOPSPowerSourceStateKey] as? String
                let onAC = (state == kIOPSACPowerValue) || isAC
                return (onAC ? .ac : .battery, max(0, min(100, percent)), isCharging)
            }
        }

        return (isAC ? .ac : .battery, 100, false)
    }

    nonisolated static func readClamshellClosed(service existingService: io_service_t = 0) -> Bool {
        let ownsService = (existingService == 0)
        let service = ownsService
            ? IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
            : existingService
        guard service != 0 else { return false }
        defer {
            if ownsService {
                IOObjectRelease(service)
            }
        }

        guard let prop = IORegistryEntryCreateCFProperty(
            service,
            "AppleClamshellState" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() else {
            return false
        }

        return (prop as? Bool) ?? false
    }

    private static func readHasExternalDisplay() -> Bool {
        var displayCount: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &displayCount) == .success, displayCount > 0 else {
            return false
        }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        guard CGGetOnlineDisplayList(displayCount, &displays, &displayCount) == .success else {
            return false
        }
        return displays.prefix(Int(displayCount)).contains { CGDisplayIsBuiltin($0) == 0 }
    }

    private static func mapThermalState(_ state: ProcessInfo.ThermalState) -> ThermalLevel {
        switch state {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .nominal
        }
    }
}
