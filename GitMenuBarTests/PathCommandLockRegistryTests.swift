@testable import GitMenuBar
import XCTest

final class PathCommandLockRegistryTests: XCTestCase {
    func testSamePathSharesLockWhileHeld() {
        let registry = GitPathCommandLockRegistry()
        let first = registry.lock(for: "/tmp/example")
        let second = registry.lock(for: "/tmp/example")
        XCTAssertIdentical(first, second)
    }

    func testDeadLocksAreDroppedOnTheNextMiss() {
        let registry = GitPathCommandLockRegistry()
        for index in 0 ..< 50 {
            _ = registry.lock(for: "/tmp/path-\(index)")
        }
        XCTAssertEqual(registry.liveCount, 0)
    }

    func testLiveLockSurvivesChurn() {
        let registry = GitPathCommandLockRegistry()
        let held = registry.lock(for: "/tmp/held")
        for index in 0 ..< 50 {
            _ = registry.lock(for: "/tmp/churn-\(index)")
        }
        XCTAssertIdentical(registry.lock(for: "/tmp/held"), held)
    }
}
