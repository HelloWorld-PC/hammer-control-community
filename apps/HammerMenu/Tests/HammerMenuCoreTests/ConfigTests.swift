import XCTest
@testable import HammerMenuCore

final class ConfigTests: XCTestCase {
    func test_parse_ignores_comments_and_unquotes_values() {
        let text = """
        # managed by hand
        PATCH_ENGINE_BIN="/opt/homebrew/bin/patch-engine"
        HAMMER_URL=https://app.hammercontrol.com
        OTHER_KEY=keep-me

        malformed line
        """

        let values = Config.parse(text)

        XCTAssertEqual(values["PATCH_ENGINE_BIN"], "/opt/homebrew/bin/patch-engine")
        XCTAssertEqual(values["HAMMER_URL"], "https://app.hammercontrol.com")
        XCTAssertEqual(values["OTHER_KEY"], "keep-me")
    }

    func test_update_preserves_comments_and_unrelated_keys() {
        let existing = """
        # local overrides
        PATCH_ENGINE_BIN=/usr/local/bin/patch-engine
        HAMMER_URL=https://old.example.com
        CUSTOM=value
        """

        let updated = Config.updatedLines(
            existing: existing,
            updates: [
                "PATCH_ENGINE_BIN": "/opt/homebrew/bin/patch-engine",
                "HAMMER_URL": "",
            ]
        )

        XCTAssertTrue(updated.contains("# local overrides"))
        XCTAssertTrue(updated.contains("CUSTOM=value"))
        XCTAssertTrue(updated.contains("PATCH_ENGINE_BIN=/opt/homebrew/bin/patch-engine"))
        XCTAssertFalse(updated.contains("HAMMER_URL="))
    }

    func test_update_appends_new_keys_with_marker() {
        let updated = Config.updatedLines(
            existing: "CUSTOM=value\n",
            updates: ["HAMMER_URL": "https://app.hammercontrol.com"]
        )

        XCTAssertTrue(updated.contains("# Managed by Hammer Control"))
        XCTAssertTrue(updated.contains("HAMMER_URL=https://app.hammercontrol.com"))
    }

    func test_executable_detection() {
        XCTAssertTrue(Config.isExecutable("/bin/sh"))
        XCTAssertFalse(Config.isExecutable("/definitely/not/a/binary"))
    }
}
