import XCTest
@testable import MarkdownHelpers

final class KeyScrollMotionTests: XCTestCase {
    func testPressFromRestGoesAllTheWayAndSlowsDown() {
        let motion = KeyScrollMotion(from: 100, to: 148, velocity: nil, at: 0)
        XCTAssertEqual(motion.state(at: 0).position, 100)
        XCTAssertEqual(motion.state(at: 0.1).position, 142, accuracy: 0.001)
        XCTAssertEqual(motion.state(at: 0.2).position, 148)
        XCTAssertTrue(motion.isOver(at: 0.2))
    }

    func testNewPressKeepsTheSpeed() {
        let first = KeyScrollMotion(from: 0, to: 48, velocity: nil, at: 0).state(at: 0.1)
        let second = KeyScrollMotion(from: first.position, to: 96, velocity: first.velocity, at: 0.1)
        XCTAssertEqual(second.state(at: 0.1).velocity, first.velocity, accuracy: 0.001)
        XCTAssertEqual(second.state(at: 0.3).position, 96)
    }

    func testPressNeverLeavesItsWay() {
        for velocity in [-5000.0, 0, 200, 5000] {
            let motion = KeyScrollMotion(from: 0, to: 48, velocity: velocity, at: 0)
            for step in 0...48 {
                let position = motion.state(at: Double(step) / 240).position
                XCTAssertTrue((0...48.0001).contains(position), "\(velocity): \(position)")
            }
        }
    }

    func testRepeatsOfAHeldKeyKeepOneSpeedInBothDirections() {
        for step in [48.0, -48] {
            var motion = hold(step, from: 0, velocity: nil, at: 0)
            for count in 1...20 {
                let time = Double(count) * 0.09
                let state = motion.state(at: time)
                motion = hold(step, from: state.position, velocity: state.velocity, at: time)
                XCTAssertEqual(motion.state(at: time).position, state.position, accuracy: 0.001)
                guard count > 4 else { continue }
                for part in 0...9 {
                    XCTAssertEqual(motion.state(at: time + Double(part) / 100).velocity, step / 0.09, accuracy: 1)
                }
            }
        }
    }

    func testHeldKeyComesToRestWithNoMoreRepeats() {
        let motion = hold(48, from: 0, velocity: 48 / 0.09, at: 0)
        XCTAssertTrue(motion.isHeld)
        XCTAssertEqual(motion.state(at: 0.1801).velocity, 48 / 0.09, accuracy: 2)
        XCTAssertTrue(motion.isOver(at: 0.331))
        XCTAssertEqual(motion.state(at: 1).position, motion.end)
        XCTAssertEqual(motion.end, 48 / 0.09 * (0.18 + 0.05), accuracy: 0.001)
    }

    func testHeldKeyStopsAtTheLimit() {
        for step in [48.0, -48] {
            let motion = hold(step, from: 0, velocity: step / 0.09, at: 0, until: step)
            XCTAssertEqual(motion.end, step)
            XCTAssertTrue(motion.isHeld)
            XCTAssertEqual(motion.state(at: 0).velocity, step / 0.09, accuracy: 0.001)
        }
    }

    func testReleaseSlowsDownFromTheSpeedOfTheHold() {
        let motion = KeyScrollMotion(from: 10, releasedAt: -533, within: -1000...1000, at: 0)
        XCTAssertFalse(motion.isHeld)
        XCTAssertEqual(motion.state(at: 0).velocity, -533)
        XCTAssertEqual(motion.state(at: 0.15).position, 10 - 533 * 0.05, accuracy: 0.001)
    }

    func testReleaseNearTheLimitStopsAtTheLimit() {
        let motion = KeyScrollMotion(from: 10, releasedAt: -533, within: 0...1000, at: 0)
        XCTAssertEqual(motion.end, 0)
        XCTAssertFalse(motion.isHeld)
    }

    func testReleaseOnTheWayToTheLimitStopsBeforeIt() {
        let held = hold(740, from: 0, velocity: 740 / 0.09, at: 0, until: 1480)
        let state = held.state(at: 0.01)
        let released = KeyScrollMotion(from: state.position, releasedAt: state.velocity, within: 0...1480, at: 0.01)
        XCTAssertEqual(held.end, 1480)
        XCTAssertLessThan(released.end, 700)
    }

    private func hold(
        _ step: Double, from: Double, velocity: Double?, at time: TimeInterval, until limit: Double? = nil
    ) -> KeyScrollMotion {
        let limit = limit ?? step * 1000
        return KeyScrollMotion(
            from: from, holding: step, every: 0.09, within: min(limit, 0)...max(limit, 0), velocity: velocity, at: time
        )
    }
}
