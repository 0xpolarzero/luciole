import Foundation
import LucioleCore

final class PreferencesStore {
    private enum Key {
        static let lockOnLidClose = "lockOnLidClose"
        static let bagBatteryFloor = "bagBatteryFloorPercent"
        static let bagAutoExitOnAC = "bagAutoExitOnAC"
        static let savedBatteryPowerMode = "savedBatteryPowerMode"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func loadPreferences() -> LuciolePreferences {
        let lockOnLidClose = defaults.object(forKey: Key.lockOnLidClose) as? Bool ?? true
        let rawFloor = defaults.object(forKey: Key.bagBatteryFloor) as? Int ?? 20
        let floor = LuciolePreferences.allowedBatteryFloors.contains(rawFloor) ? rawFloor : 20
        let autoExit = defaults.object(forKey: Key.bagAutoExitOnAC) as? Bool ?? true
        return LuciolePreferences(
            lockOnLidClose: lockOnLidClose,
            bagBatteryFloorPercent: floor,
            bagAutoExitOnAC: autoExit,
            bagThermalSeriousGraceSeconds: 30
        )
    }

    func savePreferences(_ prefs: LuciolePreferences) {
        defaults.set(prefs.lockOnLidClose, forKey: Key.lockOnLidClose)
        defaults.set(prefs.bagBatteryFloorPercent, forKey: Key.bagBatteryFloor)
        defaults.set(prefs.bagAutoExitOnAC, forKey: Key.bagAutoExitOnAC)
    }

    func loadSavedBatteryPowerMode() -> Int? {
        guard let value = defaults.object(forKey: Key.savedBatteryPowerMode) as? Int,
              (0...2).contains(value) else {
            return nil
        }
        return value
    }

    func persistSavedBatteryPowerMode(_ mode: Int?) {
        if let mode {
            defaults.set(mode, forKey: Key.savedBatteryPowerMode)
        } else {
            defaults.removeObject(forKey: Key.savedBatteryPowerMode)
        }
    }
}
