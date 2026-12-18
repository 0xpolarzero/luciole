import Foundation

public enum PowerSource: Equatable, Sendable {
    case ac
    case battery
}

public enum ThermalLevel: Int, Equatable, Comparable, Sendable {
    case nominal = 0
    case fair = 1
    case serious = 2
    case critical = 3

    public static func < (lhs: ThermalLevel, rhs: ThermalLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var frenchLabel: String {
        switch self {
        case .nominal: return "Thermique OK"
        case .fair: return "Tiède"
        case .serious: return "Chaud"
        case .critical: return "Surchauffe"
        }
    }
}

public struct PowerSnapshot: Equatable, Sendable {
    public let powerSource: PowerSource
    public let batteryPercent: Int
    public let isCharging: Bool
    public let isLidClosed: Bool
    public let hasExternalDisplay: Bool
    public let thermalLevel: ThermalLevel

    public init(
        powerSource: PowerSource,
        batteryPercent: Int,
        isCharging: Bool,
        isLidClosed: Bool,
        hasExternalDisplay: Bool,
        thermalLevel: ThermalLevel
    ) {
        self.powerSource = powerSource
        self.batteryPercent = max(0, min(100, batteryPercent))
        self.isCharging = isCharging
        self.isLidClosed = isLidClosed
        self.hasExternalDisplay = hasExternalDisplay
        self.thermalLevel = thermalLevel
    }
}
