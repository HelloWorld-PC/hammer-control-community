import XCTest
@testable import HammerMenuCore

final class FormattingTests: XCTestCase {
    func test_count_uses_singular_and_plural() {
        XCTAssertEqual(Format.count(1, "app"), "1 app")
        XCTAssertEqual(Format.count(2, "app"), "2 apps")
        XCTAssertEqual(Format.count(2, "run", "runs"), "2 runs")
    }

    func test_outcome_labels_are_human_readable() {
        XCTAssertEqual(Format.outcomeLabel("installed"), "Installed")
        XCTAssertEqual(Format.outcomeLabel("partial"), "Partly installed")
        XCTAssertEqual(Format.outcomeLabel("needs_review"), "Needs Review")
    }

    func test_short_digest_redacts_the_middle() {
        XCTAssertEqual(Format.shortDigest("sha256:abcdefghijklmnop"), "abcdefghijkl…")
        XCTAssertEqual(Format.shortDigest(nil), "Not recorded")
    }

    func test_relative_supports_past_and_future() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let past = Int(now.timeIntervalSince1970) - 3_600
        let future = Int(now.timeIntervalSince1970) + 3_600

        XCTAssertTrue(Format.relative(past, now: now).contains("ago"))
        XCTAssertTrue(Format.relative(future, now: now).contains("in"))
        XCTAssertEqual(Format.relative(nil), "Never")
    }

    func test_elapsed_is_compact() {
        let start = Date(timeIntervalSince1970: 1_000_000)

        XCTAssertEqual(Format.elapsed(since: start, now: start.addingTimeInterval(4)), "4s")
        XCTAssertEqual(Format.elapsed(since: start, now: start.addingTimeInterval(65)), "1m 5s")
    }
}
