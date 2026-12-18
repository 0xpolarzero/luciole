import Foundation

public enum DurationFormatter {
    public static func formatRemaining(_ seconds: TimeInterval) -> String {
        let clamped = max(0, Int(ceil(seconds)))
        let totalMinutes = max(1, (clamped + 59) / 60)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 && minutes > 0 {
            return String(format: "%d h %02d", hours, minutes)
        } else if hours > 0 {
            return "\(hours) h"
        } else {
            return "\(minutes) min"
        }
    }
}
