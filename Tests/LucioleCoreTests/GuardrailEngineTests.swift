import XCTest
@testable import LucioleCore

final class GuardrailEngineTests: XCTestCase {

    private let baseDate = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeSnapshot(
        powerSource: PowerSource = .ac,
        batteryPercent: Int = 80,
        isCharging: Bool = false,
        isLidClosed: Bool = false,
        hasExternalDisplay: Bool = false,
        thermalLevel: ThermalLevel = .nominal
    ) -> PowerSnapshot {
        PowerSnapshot(
            powerSource: powerSource,
            batteryPercent: batteryPercent,
            isCharging: isCharging,
            isLidClosed: isLidClosed,
            hasExternalDisplay: hasExternalDisplay,
            thermalLevel: thermalLevel
        )
    }

    func testStartupOnACDisablesSleepAndRecoversStaleBatteryMode() {
        let snap = makeSnapshot(powerSource: .ac)
        let result = GuardrailEngine.startup(snapshot: snap, staleSavedBatteryPowerMode: 0)

        XCTAssertEqual(result.mode, .acAwake)
        XCTAssertEqual(result.actions, [
            .setBatteryPowerMode(0),
            .persistSavedBatteryPowerMode(nil),
            .cancelBagExpiry,
            .cancelThermalSeriousDebounce,
            .setSleepDisabled(true)
        ])
    }

    func testStartupOnBatteryEnablesNormalSleep() {
        let snap = makeSnapshot(powerSource: .battery)
        let result = GuardrailEngine.startup(snapshot: snap, staleSavedBatteryPowerMode: nil)

        XCTAssertEqual(result.mode, .acAwake)
        XCTAssertEqual(result.actions, [
            .cancelBagExpiry,
            .cancelThermalSeriousDebounce,
            .setSleepDisabled(false)
        ])
    }

    func testACAwakeUnplugWhileLidAlreadyClosedForcesImmediateSleep() {
        let prev = makeSnapshot(powerSource: .ac, isLidClosed: true)
        let curr = makeSnapshot(powerSource: .battery, isLidClosed: true)

        let result = GuardrailEngine.handleSnapshotChange(
            previous: prev,
            current: curr,
            mode: .acAwake,
            preferences: LuciolePreferences(),
            now: baseDate
        )

        XCTAssertEqual(result.mode, .acAwake)
        XCTAssertEqual(result.actions, [.setSleepDisabled(false), .forceSleepNow])
    }

    func testACAwakeUnplugWhileLidOpenDoesNotForceSleep() {
        let prev = makeSnapshot(powerSource: .ac, isLidClosed: false)
        let curr = makeSnapshot(powerSource: .battery, isLidClosed: false)

        let result = GuardrailEngine.handleSnapshotChange(
            previous: prev,
            current: curr,
            mode: .acAwake,
            preferences: LuciolePreferences(),
            now: baseDate
        )

        XCTAssertEqual(result.mode, .acAwake)
        XCTAssertEqual(result.actions, [.setSleepDisabled(false)])
    }

    func testACAwakeClosingLidOnACLocksScreenWhenNoExternalDisplay() {
        let prev = makeSnapshot(powerSource: .ac, isLidClosed: false, hasExternalDisplay: false)
        let curr = makeSnapshot(powerSource: .ac, isLidClosed: true, hasExternalDisplay: false)

        let result = GuardrailEngine.handleSnapshotChange(
            previous: prev,
            current: curr,
            mode: .acAwake,
            preferences: LuciolePreferences(lockOnLidClose: true),
            now: baseDate
        )

        XCTAssertEqual(result.actions, [.lockScreen])
    }

    func testACAwakeClosingLidWithExternalDisplayDoesNotLockScreen() {
        let prev = makeSnapshot(powerSource: .ac, isLidClosed: false, hasExternalDisplay: true)
        let curr = makeSnapshot(powerSource: .ac, isLidClosed: true, hasExternalDisplay: true)

        let result = GuardrailEngine.handleSnapshotChange(
            previous: prev,
            current: curr,
            mode: .acAwake,
            preferences: LuciolePreferences(lockOnLidClose: true),
            now: baseDate
        )

        XCTAssertTrue(result.actions.isEmpty)
    }

    func testACAwakeClosingLidWithLockDisabledDoesNotLockScreen() {
        let prev = makeSnapshot(powerSource: .ac, isLidClosed: false)
        let curr = makeSnapshot(powerSource: .ac, isLidClosed: true)

        let result = GuardrailEngine.handleSnapshotChange(
            previous: prev,
            current: curr,
            mode: .acAwake,
            preferences: LuciolePreferences(lockOnLidClose: false),
            now: baseDate
        )

        XCTAssertTrue(result.actions.isEmpty)
    }

    func testBagModeRefusesActivationWhenBatteryAtOrBelowFloor() {
        let snap = makeSnapshot(powerSource: .battery, batteryPercent: 20)
        let outcome = GuardrailEngine.activateBagMode(
            duration: .twoHours,
            now: baseDate,
            currentMode: .acAwake,
            snapshot: snap,
            currentBatteryPowerMode: 0,
            preferences: LuciolePreferences(bagBatteryFloorPercent: 20)
        )

        XCTAssertEqual(outcome, .failure(.lowBattery(percent: 20, floor: 20)))
    }

    func testBagModeRefusesActivationWhenThermalSerious() {
        let snap = makeSnapshot(powerSource: .battery, batteryPercent: 80, thermalLevel: .serious)
        let outcome = GuardrailEngine.activateBagMode(
            duration: .oneHour,
            now: baseDate,
            currentMode: .acAwake,
            snapshot: snap,
            currentBatteryPowerMode: 0,
            preferences: LuciolePreferences()
        )

        XCTAssertEqual(outcome, .failure(.thermalTooHigh(.serious)))
    }

    func testBagModeArmedOnACDoesNotAutoExitUntilUnpluggedThenReplugged() throws {
        let snapAC = makeSnapshot(powerSource: .ac, batteryPercent: 80)
        let activated = try GuardrailEngine.activateBagMode(
            duration: .twoHours,
            now: baseDate,
            currentMode: .acAwake,
            snapshot: snapAC,
            currentBatteryPowerMode: 2,
            preferences: LuciolePreferences(bagAutoExitOnAC: true)
        ).get()

        guard case .bagMode(let session) = activated.mode else {
            return XCTFail("Expected bagMode")
        }
        XCTAssertFalse(session.hasSeenBattery)
        XCTAssertEqual(session.savedBatteryPowerMode, 2)

        // Unplug -> now running on battery
        let snapBatt = makeSnapshot(powerSource: .battery, batteryPercent: 79, isLidClosed: true)
        let onBattery = GuardrailEngine.handleSnapshotChange(
            previous: snapAC,
            current: snapBatt,
            mode: activated.mode,
            preferences: LuciolePreferences(lockOnLidClose: true, bagAutoExitOnAC: true),
            now: baseDate.addingTimeInterval(10)
        )
        XCTAssertTrue(onBattery.mode.isBagMode)
        XCTAssertEqual(onBattery.mode.bagSession?.hasSeenBattery, true)
        XCTAssertEqual(onBattery.actions, [.lockScreen])

        // Plug back into AC -> seamless handoff to AC Awake (stays awake, restores battery power mode!)
        let snapBackAC = makeSnapshot(powerSource: .ac, batteryPercent: 65, isLidClosed: true)
        let replugged = GuardrailEngine.handleSnapshotChange(
            previous: snapBatt,
            current: snapBackAC,
            mode: onBattery.mode,
            preferences: LuciolePreferences(bagAutoExitOnAC: true),
            now: baseDate.addingTimeInterval(1200)
        )
        XCTAssertEqual(replugged.mode, .acAwake)
        XCTAssertTrue(replugged.actions.contains(.setBatteryPowerMode(2)))
        XCTAssertTrue(replugged.actions.contains(.setSleepDisabled(true)))
        XCTAssertFalse(replugged.actions.contains(.forceSleepNow))
    }

    func testBagModeBatteryFloorCutoffForcesSleepWhenLidClosed() throws {
        let snap1 = makeSnapshot(powerSource: .battery, batteryPercent: 21, isLidClosed: true)
        let activated = try GuardrailEngine.activateBagMode(
            duration: .twoHours,
            now: baseDate,
            currentMode: .acAwake,
            snapshot: snap1,
            currentBatteryPowerMode: 0,
            preferences: LuciolePreferences(bagBatteryFloorPercent: 20)
        ).get()

        let snapLow = makeSnapshot(powerSource: .battery, batteryPercent: 20, isLidClosed: true)
        let cutoff = GuardrailEngine.handleSnapshotChange(
            previous: snap1,
            current: snapLow,
            mode: activated.mode,
            preferences: LuciolePreferences(bagBatteryFloorPercent: 20),
            now: baseDate.addingTimeInterval(600)
        )

        XCTAssertEqual(cutoff.mode, .acAwake)
        XCTAssertTrue(cutoff.actions.contains(.setBatteryPowerMode(0)))
        XCTAssertTrue(cutoff.actions.contains(.setSleepDisabled(false)))
        XCTAssertTrue(cutoff.actions.contains(.forceSleepNow))
    }

    func testBagModeThermalSeriousDebouncesAndCancelsOnRecovery() throws {
        let snapNominal = makeSnapshot(powerSource: .battery, batteryPercent: 70, isLidClosed: true, thermalLevel: .nominal)
        let activated = try GuardrailEngine.activateBagMode(
            duration: .twoHours,
            now: baseDate,
            currentMode: .acAwake,
            snapshot: snapNominal,
            currentBatteryPowerMode: 0,
            preferences: LuciolePreferences(bagThermalSeriousGraceSeconds: 30)
        ).get()

        // Hits serious -> starts 30s debounce, stays in Bag Mode
        let snapSerious = makeSnapshot(powerSource: .battery, batteryPercent: 70, isLidClosed: true, thermalLevel: .serious)
        let seriousStep = GuardrailEngine.handleSnapshotChange(
            previous: snapNominal,
            current: snapSerious,
            mode: activated.mode,
            preferences: LuciolePreferences(bagThermalSeriousGraceSeconds: 30),
            now: baseDate.addingTimeInterval(60)
        )
        XCTAssertTrue(seriousStep.mode.isBagMode)
        XCTAssertEqual(seriousStep.actions, [.startThermalSeriousDebounce(seconds: 30)])

        // Drops back to fair -> cancels debounce
        let snapFair = makeSnapshot(powerSource: .battery, batteryPercent: 70, isLidClosed: true, thermalLevel: .fair)
        let recovered = GuardrailEngine.handleSnapshotChange(
            previous: snapSerious,
            current: snapFair,
            mode: seriousStep.mode,
            preferences: LuciolePreferences(bagThermalSeriousGraceSeconds: 30),
            now: baseDate.addingTimeInterval(75)
        )
        XCTAssertTrue(recovered.mode.isBagMode)
        XCTAssertEqual(recovered.actions, [.cancelThermalSeriousDebounce])

        // If debounce fires while serious -> cuts off & sleeps!
        let fired = GuardrailEngine.handleThermalDebounceFired(
            mode: seriousStep.mode,
            snapshot: snapSerious
        )
        XCTAssertEqual(fired.mode, .acAwake)
        XCTAssertTrue(fired.actions.contains(.setSleepDisabled(false)))
        XCTAssertTrue(fired.actions.contains(.forceSleepNow))
    }

    func testBagModeThermalCriticalCutsOffImmediately() throws {
        let snapNominal = makeSnapshot(powerSource: .battery, batteryPercent: 70, isLidClosed: true, thermalLevel: .nominal)
        let activated = try GuardrailEngine.activateBagMode(
            duration: .unlimited,
            now: baseDate,
            currentMode: .acAwake,
            snapshot: snapNominal,
            currentBatteryPowerMode: 0,
            preferences: LuciolePreferences()
        ).get()

        let snapCrit = makeSnapshot(powerSource: .battery, batteryPercent: 70, isLidClosed: true, thermalLevel: .critical)
        let cutoff = GuardrailEngine.handleSnapshotChange(
            previous: snapNominal,
            current: snapCrit,
            mode: activated.mode,
            preferences: LuciolePreferences(),
            now: baseDate.addingTimeInterval(10)
        )

        XCTAssertEqual(cutoff.mode, .acAwake)
        XCTAssertTrue(cutoff.actions.contains(.setSleepDisabled(false)))
        XCTAssertTrue(cutoff.actions.contains(.forceSleepNow))
    }

    func testTerminationAlwaysRestoresSleepAndSavedBatteryMode() throws {
        let snap = makeSnapshot(powerSource: .battery, batteryPercent: 70)
        let activated = try GuardrailEngine.activateBagMode(
            duration: .oneHour,
            now: baseDate,
            currentMode: .acAwake,
            snapshot: snap,
            currentBatteryPowerMode: 2,
            preferences: LuciolePreferences()
        ).get()

        let actions = GuardrailEngine.handleTermination(mode: activated.mode)
        XCTAssertTrue(actions.contains(.setBatteryPowerMode(2)))
        XCTAssertTrue(actions.contains(.persistSavedBatteryPowerMode(nil)))
        XCTAssertTrue(actions.contains(.setSleepDisabled(false)))
    }

    func testDurationFormatter() {
        XCTAssertEqual(DurationFormatter.formatRemaining(7200), "2 h")
        XCTAssertEqual(DurationFormatter.formatRemaining(6120), "1 h 42")
        XCTAssertEqual(DurationFormatter.formatRemaining(900), "15 min")
        XCTAssertEqual(DurationFormatter.formatRemaining(12), "1 min")
    }

    func testSelectAlwaysSleepForcesSleepWhenLidClosedWithoutExternalDisplay() {
        let snap = makeSnapshot(powerSource: .ac, isLidClosed: true, hasExternalDisplay: false)
        let result = GuardrailEngine.selectAlwaysSleep(currentMode: .acAwake, snapshot: snap)

        XCTAssertEqual(result.mode, .alwaysSleep)
        XCTAssertEqual(result.actions, [.setSleepDisabled(false), .forceSleepNow])
    }

    func testBagModeTimerExpiryForcesSleepOnBatteryWhenLidClosed() throws {
        let snap = makeSnapshot(powerSource: .battery, batteryPercent: 60, isLidClosed: true)
        let activated = try GuardrailEngine.activateBagMode(
            duration: .oneHour,
            now: baseDate,
            currentMode: .acAwake,
            snapshot: snap,
            currentBatteryPowerMode: 2,
            preferences: LuciolePreferences()
        ).get()

        let expired = GuardrailEngine.handleBagTimerExpired(mode: activated.mode, snapshot: snap)
        XCTAssertEqual(expired.mode, .acAwake)
        XCTAssertTrue(expired.actions.contains(.setBatteryPowerMode(2)))
        XCTAssertTrue(expired.actions.contains(.setSleepDisabled(false)))
        XCTAssertTrue(expired.actions.contains(.forceSleepNow))
    }

    func testBagModeReActivationPreservesOriginalSavedBatteryMode() throws {
        let snap = makeSnapshot(powerSource: .battery, batteryPercent: 80)
        let first = try GuardrailEngine.activateBagMode(
            duration: .oneHour,
            now: baseDate,
            currentMode: .acAwake,
            snapshot: snap,
            currentBatteryPowerMode: 2,
            preferences: LuciolePreferences()
        ).get()

        // Switching duration while already in Bag Mode (now pmset reports 1) must NOT overwrite saved mode 2!
        let second = try GuardrailEngine.activateBagMode(
            duration: .fourHours,
            now: baseDate.addingTimeInterval(300),
            currentMode: first.mode,
            snapshot: snap,
            currentBatteryPowerMode: 1,
            preferences: LuciolePreferences()
        ).get()

        XCTAssertEqual(second.mode.bagSession?.savedBatteryPowerMode, 2)
        XCTAssertEqual(second.mode.bagSession?.duration, .fourHours)
    }

    func testBagModeThermalCriticalOnACSwitchesToAlwaysSleepAndSleepsIfLidClosed() throws {
        let snapAC = makeSnapshot(powerSource: .ac, batteryPercent: 80, isLidClosed: true, thermalLevel: .nominal)
        let activated = try GuardrailEngine.activateBagMode(
            duration: .twoHours,
            now: baseDate,
            currentMode: .acAwake,
            snapshot: snapAC,
            currentBatteryPowerMode: 0,
            preferences: LuciolePreferences()
        ).get()

        let snapHot = makeSnapshot(powerSource: .ac, batteryPercent: 80, isLidClosed: true, thermalLevel: .critical)
        let result = GuardrailEngine.handleSnapshotChange(
            previous: snapAC,
            current: snapHot,
            mode: activated.mode,
            preferences: LuciolePreferences(),
            now: baseDate.addingTimeInterval(60)
        )

        XCTAssertEqual(result.mode, .alwaysSleep)
        XCTAssertTrue(result.actions.contains(.setSleepDisabled(false)))
        XCTAssertTrue(result.actions.contains(.forceSleepNow))
    }
}
