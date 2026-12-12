import XCTest
@testable import HammerMenuCore

final class StatusReportTests: XCTestCase {
    func test_decodes_the_full_status_shape() throws {
        let json = """
        {
          "engine_version": "0.2.5",
          "last_run": 1765500000,
          "pending_updates": [
            {
              "app": "Slack",
              "app_id": "slack",
              "installed_version": "4.41.0",
              "latest_version": "4.41.98",
              "deferrals_left": 2,
              "defer_until": 1765600000
            }
          ],
          "pending_count": 1,
          "deferrals_left": 2,
          "last_error": "one app failed",
          "last_report": 1765500000,
          "last_report_error": null,
          "catalog": {
            "source": "https://catalog.example.com/catalog.json",
            "digest": "sha256:abcdef",
            "schema_version": 2,
            "loaded_at": 1765500000
          },
          "effective_interval_hours": 4,
          "last_check": 1765500000,
          "next_check": 1765514400,
          "managed_apps": [
            {
              "app": "Chrome",
              "app_id": "chrome",
              "manager": "Jamf",
              "installed_version": "140.0"
            }
          ],
          "app_history": [
            {
              "app": "Slack",
              "app_id": "slack",
              "entries": [
                {
                  "at": 1765400000,
                  "outcome": "installed",
                  "version": "4.41.98",
                  "detail": null
                }
              ]
            }
          ],
          "recent_runs": [
            {
              "at": 1765400000,
              "outcome": "installed",
              "installed": 1,
              "failed": 0,
              "detail": "Slack updated"
            }
          ]
        }
        """

        let report = try JSONDecoder().decode(
            StatusReport.self,
            from: Data(json.utf8)
        )

        XCTAssertEqual(report.engineVersion, "0.2.5")
        XCTAssertEqual(report.pendingCount, 1)
        XCTAssertEqual(report.pendingUpdates.first?.app, "Slack")
        XCTAssertEqual(report.pendingUpdates.first?.deferralsLeft, 2)
        XCTAssertEqual(report.lastReport, 1765500000)
        XCTAssertNil(report.lastReportError)
        XCTAssertEqual(report.catalog?.schemaVersion, 2)
        XCTAssertEqual(report.effectiveIntervalHours, 4)
        XCTAssertEqual(report.managedApps.first?.manager, "Jamf")
        XCTAssertEqual(report.appHistory.first?.entries.first?.outcome, "installed")
        XCTAssertEqual(report.recentRuns.first?.installed, 1)
    }

    func test_decodes_a_minimal_status_shape_with_defaults() throws {
        let json = """
        {
          "engine_version": "0.1.0",
          "pending_updates": [],
          "pending_count": 0,
          "deferrals_left": 0
        }
        """

        let report = try JSONDecoder().decode(
            StatusReport.self,
            from: Data(json.utf8)
        )

        XCTAssertTrue(report.isUpToDate)
        XCTAssertNil(report.catalog)
        XCTAssertEqual(report.effectiveIntervalHours, 0)
        XCTAssertTrue(report.managedApps.isEmpty)
        XCTAssertTrue(report.recentRuns.isEmpty)
    }
}
