import Foundation

public enum BagModeDuration: Equatable, Hashable, Sendable, CaseIterable {
    case oneHour
    case twoHours
    case fourHours
    case unlimited

    public var seconds: TimeInterval? {
        switch self {
        case .oneHour: return 3_600
        case .twoHours: return 7_200
        case .fourHours: return 14_400
        case .unlimited: return nil
        }
    }

    public var menuTitle: String {
        switch self {
        case .oneHour: return "1 heure"
        case .twoHours: return "2 heures"
        case .fourHours: return "4 heures"
        case .unlimited: return "Sans limite"
        }
    }
}

public struct BagModeSession: Equatable, Sendable {
    public let startedAt: Date
    public let duration: BagModeDuration
    public var expiresAt: Date?
    public var hasSeenBattery: Bool
    public let savedBatteryPowerMode: Int

    public init(
        startedAt: Date,
        duration: BagModeDuration,
        expiresAt: Date?,
        hasSeenBattery: Bool,
        savedBatteryPowerMode: Int
    ) {
        self.startedAt = startedAt
        self.duration = duration
        self.expiresAt = expiresAt
        self.hasSeenBattery = hasSeenBattery
        self.savedBatteryPowerMode = savedBatteryPowerMode
    }

    public func remainingSeconds(at now: Date) -> TimeInterval? {
        guard let expiresAt else { return nil }
        return max(0, expiresAt.timeIntervalSince(now))
    }
}

public enum LucioleMode: Equatable, Sendable {
    case acAwake
    case bagMode(BagModeSession)
    case alwaysSleep

    public var isBagMode: Bool {
        if case .bagMode = self { return true }
        return false
    }

    public var bagSession: BagModeSession? {
        if case .bagMode(let session) = self { return session }
        return nil
    }
}
