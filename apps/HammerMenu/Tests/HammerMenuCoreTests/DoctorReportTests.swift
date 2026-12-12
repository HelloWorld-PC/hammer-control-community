import XCTest
@testable import HammerMenuCore

final class DoctorReportTests: XCTestCase {
    func test_decodes_doctor_output() throws {
        let json = """
        {
          "engine_version": "0.2.5",
          "checks": [
            { "name": "helper", "status": "ok", "detail": "daemon loaded" },
            { "name": "catalog", "status": "warn", "detail": "catalog is older than 24h" },
            { "name": "profile", "status": "fail", "detail": "profile is missing" }
          ],
          "summary": { "ok": 1, "warn": 1, "fail": 1 }
        }
        """

        let report = try JSONDecoder().decode(
            DoctorReport.self,
            from: Data(json.utf8)
        )

        XCTAssertEqual(report.engineVersion, "0.2.5")
        XCTAssertEqual(report.checks.count, 3)
        XCTAssertEqual(report.summary.fail, 1)
        XCTAssertEqual(report.checks[2].status, "fail")
    }

    func test_version_comparison_handles_prefixes_and_lengths() {
        XCTAssertEqual(VersionComparator.compare("0.2.5", "0.2.6"), .orderedAscending)
        XCTAssertEqual(VersionComparator.compare("v0.2.10", "0.2.9"), .orderedDescending)
        XCTAssertEqual(VersionComparator.compare("0.2", "0.2.0"), .orderedSame)
        XCTAssertEqual(VersionComparator.compare("1.0.0", "1.0.0"), .orderedSame)
    }
}
