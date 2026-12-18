import Foundation
import LucioleCore

@MainActor
final class LucioleCoordinator {
    private let monitor: SystemMonitor
    private let power: PowerController
    private let store: PreferencesStore
    private let notifications: NotificationService

    private(set) var mode: LucioleMode = .acAwake
    private(set) var snapshot: PowerSnapshot
    private(set) var preferences: LuciolePreferences
    private(set) var isHelperReady: Bool = false

    var onStateChanged: (() -> Void)?

    private var bagExpiryTimer: DispatchSourceTimer?
    private var thermalDebounceTimer: DispatchSourceTimer?

    init(
        monitor: SystemMonitor = SystemMonitor(),
        power: PowerController = PowerController(),
        store: PreferencesStore = PreferencesStore(),
        notifications: NotificationService = NotificationService()
    ) {
        self.monitor = monitor
        self.power = power
        self.store = store
        self.notifications = notifications
        self.preferences = store.loadPreferences()
        self.snapshot = monitor.readCurrentSnapshot()
    }

    func start() {
        isHelperReady = power.isHelperConfigured()
        snapshot = monitor.start()

        let boot = GuardrailEngine.startup(
            snapshot: snapshot,
            staleSavedBatteryPowerMode: store.loadSavedBatteryPowerMode()
        )
        mode = boot.mode
        execute(boot.actions, synchronous: false)

        monitor.onSnapshotChange = { [weak self] next in
            self?.handleSnapshotUpdate(next)
        }

        notifications.requestPermissionIfNeeded()
        onStateChanged?()
    }

    func recheckHelperAuthorization() {
        isHelperReady = power.isHelperConfigured()
        if isHelperReady {
            // Re-apply desired state cleanly once authorized.
            let desiredSleepDisabled = GuardrailEngine.willStayAwakeWithLidClosed(mode: mode, snapshot: snapshot)
            power.setSleepDisabled(desiredSleepDisabled)
        }
        onStateChanged?()
    }

    func selectACAwake() {
        refreshSnapshotSilently()
        let result = GuardrailEngine.selectACAwake(currentMode: mode, snapshot: snapshot)
        apply(result)
    }

    func selectAlwaysSleep() {
        refreshSnapshotSilently()
        let result = GuardrailEngine.selectAlwaysSleep(currentMode: mode, snapshot: snapshot)
        apply(result)
    }

    func activateBagMode(duration: BagModeDuration) {
        refreshSnapshotSilently()
        let currentBattMode = power.readCurrentBatteryPowerMode()
        let outcome = GuardrailEngine.activateBagMode(
            duration: duration,
            now: Date(),
            currentMode: mode,
            snapshot: snapshot,
            currentBatteryPowerMode: currentBattMode,
            preferences: preferences
        )

        switch outcome {
        case .success(let result):
            apply(result)
        case .failure(let rejection):
            notifications.send(
                title: rejection.notificationTitle,
                body: rejection.notificationBody
            )
            onStateChanged?()
        }
    }

    func extendBagModeByOneHour() {
        let result = GuardrailEngine.extendBagMode(
            by: 3_600,
            now: Date(),
            currentMode: mode
        )
        apply(result)
    }

    func setLockOnLidClose(_ enabled: Bool) {
        preferences.lockOnLidClose = enabled
        store.savePreferences(preferences)
        onStateChanged?()
    }

    func setBagBatteryFloor(_ percent: Int) {
        preferences.bagBatteryFloorPercent = percent
        store.savePreferences(preferences)

        // Immediately enforce new floor if currently in Bag Mode on battery.
        let prev = snapshot
        refreshSnapshotSilently()
        let result = GuardrailEngine.handleSnapshotChange(
            previous: prev,
            current: snapshot,
            mode: mode,
            preferences: preferences,
            now: Date()
        )
        apply(result)
    }

    func setBagAutoExitOnAC(_ enabled: Bool) {
        preferences.bagAutoExitOnAC = enabled
        store.savePreferences(preferences)
        onStateChanged?()
    }

    func refreshForMenuOpen() {
        let current = monitor.readCurrentSnapshot()
        if current != snapshot {
            handleSnapshotUpdate(current)
        } else {
            // Defensively check bag timer expiry on menu open too.
            if case .bagMode(let session) = mode,
               let expiresAt = session.expiresAt,
               Date() >= expiresAt {
                let result = GuardrailEngine.handleBagTimerExpired(mode: mode, snapshot: snapshot)
                apply(result)
            }
        }
    }

    func shutdownSynchronously() {
        monitor.stop()
        let actions = GuardrailEngine.handleTermination(mode: mode)
        mode = .alwaysSleep
        execute(actions, synchronous: true)
    }

    // MARK: - Private

    private func refreshSnapshotSilently() {
        snapshot = monitor.readCurrentSnapshot()
    }

    private func handleSnapshotUpdate(_ next: PowerSnapshot) {
        let previous = snapshot
        snapshot = next
        let result = GuardrailEngine.handleSnapshotChange(
            previous: previous,
            current: next,
            mode: mode,
            preferences: preferences,
            now: Date()
        )
        apply(result)
    }

    private func apply(_ result: TransitionResult) {
        mode = result.mode
        execute(result.actions, synchronous: false)
        onStateChanged?()
    }

    private func execute(_ actions: [LucioleAction], synchronous: Bool) {
        for action in actions {
            switch action {
            case .setSleepDisabled(let disabled):
                if isHelperReady {
                    power.setSleepDisabled(disabled, synchronous: synchronous)
                }
            case .setBatteryPowerMode(let value):
                if isHelperReady {
                    power.setBatteryPowerMode(value, synchronous: synchronous)
                }
            case .persistSavedBatteryPowerMode(let value):
                store.persistSavedBatteryPowerMode(value)
            case .forceSleepNow:
                power.forceSleepIfLidClosed()
            case .lockScreen:
                power.lockScreenImmediately()
            case .scheduleBagExpiry(let date):
                scheduleBagExpiry(at: date)
            case .cancelBagExpiry:
                cancelBagExpiry()
            case .startThermalSeriousDebounce(let seconds):
                startThermalDebounce(seconds: seconds)
            case .cancelThermalSeriousDebounce:
                cancelThermalDebounce()
            case .notify(let title, let body):
                notifications.send(title: title, body: body)
            }
        }
    }

    private func scheduleBagExpiry(at date: Date) {
        cancelBagExpiry()
        let delay = max(1, date.timeIntervalSinceNow)
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + delay, leeway: .seconds(2))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.cancelBagExpiry()
                self.refreshSnapshotSilently()
                let result = GuardrailEngine.handleBagTimerExpired(mode: self.mode, snapshot: self.snapshot)
                self.apply(result)
            }
        }
        timer.resume()
        bagExpiryTimer = timer
    }

    private func cancelBagExpiry() {
        bagExpiryTimer?.cancel()
        bagExpiryTimer = nil
    }

    private func startThermalDebounce(seconds: TimeInterval) {
        guard thermalDebounceTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + max(1, seconds), leeway: .seconds(1))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.cancelThermalDebounce()
                self.refreshSnapshotSilently()
                let result = GuardrailEngine.handleThermalDebounceFired(mode: self.mode, snapshot: self.snapshot)
                self.apply(result)
            }
        }
        timer.resume()
        thermalDebounceTimer = timer
    }

    private func cancelThermalDebounce() {
        thermalDebounceTimer?.cancel()
        thermalDebounceTimer = nil
    }
}
