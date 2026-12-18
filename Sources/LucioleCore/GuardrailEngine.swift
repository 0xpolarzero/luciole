import Foundation

public enum GuardrailReason: Equatable, Sendable {
    case lowBattery(percent: Int, floor: Int)
    case thermalSerious
    case thermalCritical
    case timerExpired
    case pluggedIntoAC
}

public enum ActivationRejection: Error, Equatable, Sendable {
    case lowBattery(percent: Int, floor: Int)
    case thermalTooHigh(ThermalLevel)

    public var notificationTitle: String {
        switch self {
        case .lowBattery:
            return "Bag Mode indisponible"
        case .thermalTooHigh:
            return "Bag Mode bloqué par sécurité"
        }
    }

    public var notificationBody: String {
        switch self {
        case .lowBattery(let percent, let floor):
            return "Batterie trop faible (\(percent) %). Recharge au-dessus de \(floor) % pour activer le Bag Mode."
        case .thermalTooHigh:
            return "La température du Mac est trop élevée. Attends qu’il refroidisse avant d’activer le Bag Mode."
        }
    }
}

public enum LucioleAction: Equatable, Sendable {
    case setSleepDisabled(Bool)
    case setBatteryPowerMode(Int)
    case persistSavedBatteryPowerMode(Int?)
    case forceSleepNow
    case lockScreen
    case scheduleBagExpiry(Date)
    case cancelBagExpiry
    case startThermalSeriousDebounce(seconds: TimeInterval)
    case cancelThermalSeriousDebounce
    case notify(title: String, body: String)
}

public struct TransitionResult: Equatable, Sendable {
    public let mode: LucioleMode
    public let actions: [LucioleAction]

    public init(mode: LucioleMode, actions: [LucioleAction]) {
        self.mode = mode
        self.actions = actions
    }
}

public enum GuardrailEngine {

    /// Bootstraps Luciole safely on launch. Always enters `.acAwake` (never residual Bag Mode)
    /// and recovers any saved battery power mode left behind by an unclean exit.
    public static func startup(
        snapshot: PowerSnapshot,
        staleSavedBatteryPowerMode: Int?
    ) -> TransitionResult {
        var actions: [LucioleAction] = []
        if let stale = staleSavedBatteryPowerMode {
            actions.append(.setBatteryPowerMode(stale))
            actions.append(.persistSavedBatteryPowerMode(nil))
        }
        actions.append(.cancelBagExpiry)
        actions.append(.cancelThermalSeriousDebounce)
        actions.append(.setSleepDisabled(snapshot.powerSource == .ac))
        return TransitionResult(mode: .acAwake, actions: actions)
    }

    /// Switches to Secteur actif (stays awake on AC, normal sleep on battery).
    public static func selectACAwake(
        currentMode: LucioleMode,
        snapshot: PowerSnapshot
    ) -> TransitionResult {
        var actions: [LucioleAction] = []
        if case .bagMode(let session) = currentMode {
            actions.append(.cancelBagExpiry)
            actions.append(.cancelThermalSeriousDebounce)
            actions.append(.setBatteryPowerMode(session.savedBatteryPowerMode))
            actions.append(.persistSavedBatteryPowerMode(nil))
        }

        let disableSleep = snapshot.powerSource == .ac
        actions.append(.setSleepDisabled(disableSleep))
        if !disableSleep && snapshot.isLidClosed {
            actions.append(.forceSleepNow)
        }
        return TransitionResult(mode: .acAwake, actions: actions)
    }

    /// Switches to Veille totale (normal sleep on both AC and battery).
    public static func selectAlwaysSleep(
        currentMode: LucioleMode,
        snapshot: PowerSnapshot
    ) -> TransitionResult {
        var actions: [LucioleAction] = []
        if case .bagMode(let session) = currentMode {
            actions.append(.cancelBagExpiry)
            actions.append(.cancelThermalSeriousDebounce)
            actions.append(.setBatteryPowerMode(session.savedBatteryPowerMode))
            actions.append(.persistSavedBatteryPowerMode(nil))
        }

        actions.append(.setSleepDisabled(false))
        if snapshot.isLidClosed && !(snapshot.powerSource == .ac && snapshot.hasExternalDisplay) {
            actions.append(.forceSleepNow)
        }
        return TransitionResult(mode: .alwaysSleep, actions: actions)
    }

    /// Activates (or updates duration of) Bag Mode after validating thermal and battery guardrails.
    public static func activateBagMode(
        duration: BagModeDuration,
        now: Date,
        currentMode: LucioleMode,
        snapshot: PowerSnapshot,
        currentBatteryPowerMode: Int,
        preferences: LuciolePreferences
    ) -> Result<TransitionResult, ActivationRejection> {
        if snapshot.thermalLevel >= .serious {
            return .failure(.thermalTooHigh(snapshot.thermalLevel))
        }
        if snapshot.batteryPercent <= preferences.bagBatteryFloorPercent {
            return .failure(.lowBattery(
                percent: snapshot.batteryPercent,
                floor: preferences.bagBatteryFloorPercent
            ))
        }

        let preservedBatteryMode: Int
        let hasSeenBattery: Bool
        if case .bagMode(let existing) = currentMode {
            preservedBatteryMode = existing.savedBatteryPowerMode
            hasSeenBattery = existing.hasSeenBattery || snapshot.powerSource == .battery
        } else {
            preservedBatteryMode = currentBatteryPowerMode
            hasSeenBattery = snapshot.powerSource == .battery
        }

        let expiresAt = duration.seconds.map { now.addingTimeInterval($0) }
        let session = BagModeSession(
            startedAt: now,
            duration: duration,
            expiresAt: expiresAt,
            hasSeenBattery: hasSeenBattery,
            savedBatteryPowerMode: preservedBatteryMode
        )

        var actions: [LucioleAction] = [
            .persistSavedBatteryPowerMode(preservedBatteryMode),
            .setSleepDisabled(true),
            .setBatteryPowerMode(1),
            .cancelThermalSeriousDebounce
        ]

        if let expiresAt {
            actions.append(.scheduleBagExpiry(expiresAt))
        } else {
            actions.append(.cancelBagExpiry)
        }

        return .success(TransitionResult(mode: .bagMode(session), actions: actions))
    }

    /// Extends an active Bag Mode session by a fixed increment (e.g. +1 hour).
    public static func extendBagMode(
        by extraSeconds: TimeInterval,
        now: Date,
        currentMode: LucioleMode
    ) -> TransitionResult {
        guard case .bagMode(var session) = currentMode else {
            return TransitionResult(mode: currentMode, actions: [])
        }

        let base = max(now, session.expiresAt ?? now)
        let newExpiry = base.addingTimeInterval(extraSeconds)
        session.expiresAt = newExpiry
        return TransitionResult(
            mode: .bagMode(session),
            actions: [.scheduleBagExpiry(newExpiry)]
        )
    }

    /// Evaluates every system state transition (power source, battery %, lid state, thermal level).
    public static func handleSnapshotChange(
        previous: PowerSnapshot,
        current: PowerSnapshot,
        mode: LucioleMode,
        preferences: LuciolePreferences,
        now: Date
    ) -> TransitionResult {
        var nextMode = mode
        var actions: [LucioleAction] = []

        switch mode {
        case .alwaysSleep:
            break

        case .acAwake:
            if previous.powerSource != current.powerSource {
                if current.powerSource == .ac {
                    actions.append(.setSleepDisabled(true))
                } else {
                    actions.append(.setSleepDisabled(false))
                    if current.isLidClosed {
                        actions.append(.forceSleepNow)
                    }
                }
            }

        case .bagMode(var session):
            if let expiresAt = session.expiresAt, now >= expiresAt {
                return exitBagMode(
                    session: session,
                    reason: .timerExpired,
                    snapshot: current
                )
            }

            if current.powerSource == .battery {
                session.hasSeenBattery = true
            }

            // Re-plugging into AC after running on battery smoothly hands off to AC Awake.
            if preferences.bagAutoExitOnAC &&
                session.hasSeenBattery &&
                previous.powerSource == .battery &&
                current.powerSource == .ac {
                return exitBagMode(
                    session: session,
                    reason: .pluggedIntoAC,
                    snapshot: current
                )
            }

            // Battery floor guardrail on battery power.
            if current.powerSource == .battery &&
                current.batteryPercent <= preferences.bagBatteryFloorPercent {
                return exitBagMode(
                    session: session,
                    reason: .lowBattery(
                        percent: current.batteryPercent,
                        floor: preferences.bagBatteryFloorPercent
                    ),
                    snapshot: current
                )
            }

            // Thermal guardrail: critical is immediate, serious is debounced.
            if current.thermalLevel == .critical {
                return exitBagMode(
                    session: session,
                    reason: .thermalCritical,
                    snapshot: current
                )
            } else if current.thermalLevel == .serious {
                if previous.thermalLevel < .serious {
                    actions.append(.startThermalSeriousDebounce(seconds: preferences.bagThermalSeriousGraceSeconds))
                }
            } else if previous.thermalLevel >= .serious {
                actions.append(.cancelThermalSeriousDebounce)
            }

            nextMode = .bagMode(session)
        }

        // Auto-lock screen on lid close ONLY when Luciole is keeping the Mac awake without an external display
        // and we are not forcing sleep right now.
        let lidJustClosed = !previous.isLidClosed && current.isLidClosed
        let forcingSleep = actions.contains(.forceSleepNow)
        if lidJustClosed &&
            !forcingSleep &&
            preferences.lockOnLidClose &&
            !current.hasExternalDisplay &&
            willStayAwakeWithLidClosed(mode: nextMode, snapshot: current) {
            actions.append(.lockScreen)
        }

        return TransitionResult(mode: nextMode, actions: actions)
    }

    public static func handleThermalDebounceFired(
        mode: LucioleMode,
        snapshot: PowerSnapshot
    ) -> TransitionResult {
        guard case .bagMode(let session) = mode,
              snapshot.thermalLevel >= .serious else {
            return TransitionResult(mode: mode, actions: [])
        }
        return exitBagMode(
            session: session,
            reason: .thermalSerious,
            snapshot: snapshot
        )
    }

    public static func handleBagTimerExpired(
        mode: LucioleMode,
        snapshot: PowerSnapshot
    ) -> TransitionResult {
        guard case .bagMode(let session) = mode else {
            return TransitionResult(mode: mode, actions: [])
        }
        return exitBagMode(
            session: session,
            reason: .timerExpired,
            snapshot: snapshot
        )
    }

    /// Restores normal macOS sleep and any saved battery power mode cleanly on app termination.
    public static func handleTermination(mode: LucioleMode) -> [LucioleAction] {
        var actions: [LucioleAction] = [
            .cancelBagExpiry,
            .cancelThermalSeriousDebounce
        ]
        if case .bagMode(let session) = mode {
            actions.append(.setBatteryPowerMode(session.savedBatteryPowerMode))
            actions.append(.persistSavedBatteryPowerMode(nil))
        }
        actions.append(.setSleepDisabled(false))
        return actions
    }

    public static func willStayAwakeWithLidClosed(
        mode: LucioleMode,
        snapshot: PowerSnapshot
    ) -> Bool {
        switch mode {
        case .alwaysSleep:
            return false
        case .acAwake:
            return snapshot.powerSource == .ac
        case .bagMode:
            return true
        }
    }

    private static func exitBagMode(
        session: BagModeSession,
        reason: GuardrailReason,
        snapshot: PowerSnapshot
    ) -> TransitionResult {
        var actions: [LucioleAction] = [
            .cancelBagExpiry,
            .cancelThermalSeriousDebounce,
            .setBatteryPowerMode(session.savedBatteryPowerMode),
            .persistSavedBatteryPowerMode(nil)
        ]

        let staysAwakeOnAC = snapshot.powerSource == .ac
        actions.append(.setSleepDisabled(staysAwakeOnAC))

        let (title, body): (String, String)
        switch reason {
        case .lowBattery(let percent, let floor):
            title = "Bag Mode coupé · Batterie à \(percent) %"
            body = "Seuil de sécurité (\(floor) %) atteint. Retour en Secteur actif et veille réactivée."
        case .thermalSerious:
            title = "Bag Mode coupé · Température élevée"
            body = "Chaleur soutenue détectée. Veille réactivée pour laisser le Mac refroidir."
        case .thermalCritical:
            title = "Bag Mode coupé · Surchauffe critique"
            body = "Protection thermique d’urgence déclenchée. Mise en veille pour protéger le Mac."
        case .timerExpired:
            title = "Bag Mode terminé"
            body = "Durée écoulée. Retour automatique en mode Secteur actif."
        case .pluggedIntoAC:
            title = "Bag Mode terminé · Branché sur secteur"
            body = "Passé automatiquement en Secteur actif (tes tâches continuent sans interruption)."
        }

        actions.append(.notify(title: title, body: body))

        // If on battery and lid is closed, force immediate sleep so the Mac doesn't linger awake in a bag.
        // For thermal cutoffs on AC with lid closed, also respect safety by forcing sleep if requested:
        // on AC thermal cutoff we switch to alwaysSleep? Better: exit to alwaysSleep on thermal cutoff on AC,
        // or exit to acAwake when on battery. Wait — let's keep thermal safety unconditional if lid is closed!
        if reason == .thermalSerious || reason == .thermalCritical {
            if staysAwakeOnAC {
                // Don't leave it awake hot with lid closed even if plugged in.
                if let idx = actions.firstIndex(of: .setSleepDisabled(true)) {
                    actions[idx] = .setSleepDisabled(false)
                }
                if snapshot.isLidClosed {
                    actions.append(.forceSleepNow)
                }
                return TransitionResult(mode: .alwaysSleep, actions: actions)
            }
        }

        if !staysAwakeOnAC && snapshot.isLidClosed {
            actions.append(.forceSleepNow)
        }

        return TransitionResult(mode: .acAwake, actions: actions)
    }
}
