import Foundation

nonisolated struct KeyScrollMotion: Sendable {
    private static let pressDuration: TimeInterval = 0.2
    private static let settleDuration: TimeInterval = 0.15
    private static let speedUpTime: TimeInterval = 0.04
    private static let shortestHold: TimeInterval = 0.1

    let end: Double
    private(set) var isHeld = false
    private let from: Double
    private let start: TimeInterval
    private let velocity: Double
    private let holdSpeed: Double
    private let holdDuration: TimeInterval
    private let settleFrom: Double
    private let settleVelocity: Double
    private let settle: TimeInterval

    init(from: Double, to end: Double, velocity: Double?, at time: TimeInterval) {
        let fastest = 3 * (end - from) / Self.pressDuration
        let velocity = min(max(velocity ?? fastest, min(fastest, 0)), max(fastest, 0))
        self.end = end
        self.from = from
        start = time
        self.velocity = velocity
        holdSpeed = 0
        holdDuration = 0
        settleFrom = from
        settleVelocity = velocity
        settle = Self.pressDuration
    }

    init(
        from: Double, holding step: Double, every interval: TimeInterval, within limits: ClosedRange<Double>,
        velocity: Double?, at time: TimeInterval
    ) {
        let speed = step / interval
        let velocity = velocity ?? 0
        let held = Self(
            from: from, speed: speed, for: max(interval * 2, Self.shortestHold),
            velocity: velocity * speed > 0 ? velocity : 0, at: time
        )
        self = held.kept(within: limits, from: from, velocity: velocity, at: time)
        isHeld = true
    }

    init(from: Double, releasedAt velocity: Double, within limits: ClosedRange<Double>, at time: TimeInterval) {
        self = Self(from: from, speed: velocity, for: 0, velocity: velocity, at: time)
            .kept(within: limits, from: from, velocity: velocity, at: time)
    }

    private func kept(
        within limits: ClosedRange<Double>, from: Double, velocity: Double, at time: TimeInterval
    ) -> Self {
        guard !limits.contains(end) else { return self }
        return Self(from: from, to: min(max(end, limits.lowerBound), limits.upperBound), velocity: velocity, at: time)
    }

    private init(from: Double, speed: Double, for duration: TimeInterval, velocity: Double, at time: TimeInterval) {
        let held = Self.hold(from: from, velocity: velocity, speed: speed, elapsed: duration)
        end = held.position + held.velocity * Self.settleDuration / 3
        self.from = from
        start = time
        self.velocity = velocity
        holdSpeed = speed
        holdDuration = duration
        settleFrom = held.position
        settleVelocity = held.velocity
        settle = Self.settleDuration
    }

    func isOver(at time: TimeInterval) -> Bool { time >= start + holdDuration + settle }

    func state(at time: TimeInterval) -> (position: Double, velocity: Double) {
        let elapsed = max(time - start, 0)
        guard elapsed >= holdDuration else {
            return Self.hold(from: from, velocity: velocity, speed: holdSpeed, elapsed: elapsed)
        }
        guard !isOver(at: time) else { return (end, 0) }
        let p = (elapsed - holdDuration) / settle
        let distance = end - settleFrom
        return (
            settleFrom + settleVelocity * settle * p * (1 - p) * (1 - p) + distance * p * p * (3 - 2 * p),
            settleVelocity * (1 - p) * (1 - 3 * p) + distance / settle * 6 * p * (1 - p)
        )
    }

    private static func hold(
        from: Double, velocity: Double, speed: Double, elapsed: TimeInterval
    ) -> (position: Double, velocity: Double) {
        let fade = exp(-elapsed / speedUpTime)
        return (
            from + speed * elapsed + (velocity - speed) * speedUpTime * (1 - fade),
            speed + (velocity - speed) * fade
        )
    }
}
