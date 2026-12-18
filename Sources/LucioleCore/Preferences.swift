import Foundation

public struct LuciolePreferences: Equatable, Sendable {
    public static let allowedBatteryFloors: [Int] = [15, 20, 25, 30]

    public var lockOnLidClose: Bool
    public var bagBatteryFloorPercent: Int
    public var bagAutoExitOnAC: Bool
    public var bagThermalSeriousGraceSeconds: TimeInterval

    public init(
        lockOnLidClose: Bool = true,
        bagBatteryFloorPercent: Int = 20,
        bagAutoExitOnAC: Bool = true,
        bagThermalSeriousGraceSeconds: TimeInterval = 30
    ) {
        self.lockOnLidClose = lockOnLidClose
        self.bagBatteryFloorPercent = bagBatteryFloorPercent
        self.bagAutoExitOnAC = bagAutoExitOnAC
        self.bagThermalSeriousGraceSeconds = bagThermalSeriousGraceSeconds
    }
}
