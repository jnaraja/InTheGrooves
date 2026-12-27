import Foundation

/// Milestone 11: Dance Floor target game. Scores a putt by how close its estimated roll (RollEstimate) ends to the
/// target distance, and keeps the groove streak (putts in a row scoring >= `streakPoints`). Game rules, not a
/// measurement: the distances it uses are estimates.
public enum GrooveTier: Int, CaseIterable, Codable {
    case offBeat = 0, onBeat = 1, inThePocket = 2, perfectPitch = 3

    public var points: Int { rawValue }
    public var name: String {
        switch self {
        case .perfectPitch: return "Perfect Pitch"
        case .inThePocket: return "In the Pocket"
        case .onBeat: return "On Beat"
        case .offBeat: return "Off Beat"
        }
    }

    /// Tier for a miss of `missFt` feet (absolute): <= 0.5 ft, <= 1 ft, <= 2 ft, else Off Beat.
    public static func forMiss(ft missFt: Double) -> GrooveTier {
        let m = abs(missFt)
        if m <= 0.5 { return .perfectPitch }
        if m <= 1.0 { return .inThePocket }
        if m <= 2.0 { return .onBeat }
        return .offBeat
    }
}

public struct GrooveScore {
    public static let streakPoints = 2
    public private(set) var score = 0
    public private(set) var putts = 0
    public private(set) var streak = 0
    public private(set) var bestStreak = 0

    public init() {}

    /// Scores one putt: estimate and target in feet. Returns the tier and the signed miss (+ long, - short).
    @discardableResult
    public mutating func add(estimateFt: Double, targetFt: Double) -> (tier: GrooveTier, missFt: Double) {
        let miss = estimateFt - targetFt
        let tier = GrooveTier.forMiss(ft: miss)
        score += tier.points
        putts += 1
        streak = tier.points >= Self.streakPoints ? streak + 1 : 0
        bestStreak = max(bestStreak, streak)
        return (tier, miss)
    }

    /// Undulation (Milestone 12): scores by distance from the hole (ft, any direction); a holed putt is 0.
    @discardableResult
    public mutating func add(distanceFromHoleFt d: Double) -> GrooveTier {
        let tier = GrooveTier.forMiss(ft: d)
        score += tier.points
        putts += 1
        streak = tier.points >= Self.streakPoints ? streak + 1 : 0
        bestStreak = max(bestStreak, streak)
        return tier
    }
}
