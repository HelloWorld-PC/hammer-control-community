import XCTest
@testable import HammerMenuCore

final class PqReportTests: XCTestCase {
    func test_decodes_the_report_and_computes_readiness() throws {
        let json = """
        {
          "tool": "pq-doctor",
          "version": "0.17.0",
          "schema_version": "1.1",
          "hostname": "warship",
          "generated_at_unix": 1797320182,
          "counts": {"pq": 8, "partial": 2, "not_pq": 8, "unknown": 0, "info": 1, "total": 19},
          "coverage": {"pq": 8, "partial": 2, "not_pq": 8, "unknown": 0, "total": 18, "percent": 44},
          "findings": [
            {
              "id": "system-openssl",
              "layer": "System OpenSSL",
              "status": "not_pq",
              "detail": "LibreSSL",
              "check": "system-openssl",
              "fix": {
                "summary": "Install Homebrew OpenSSL",
                "steps": [{"text": "Install", "code": "brew install openssl"}],
                "verify": "openssl version"
              }
            }
          ]
        }
        """

        let report = try JSONDecoder().decode(PqReport.self, from: Data(json.utf8))

        XCTAssertEqual(report.version, "0.17.0")
        XCTAssertEqual(report.readiness, "not_ready")
        XCTAssertEqual(report.coveragePercent, 44)
        XCTAssertEqual(report.findings.count, 1)
        XCTAssertEqual(report.findings[0].statusLabel, "Classical")
        XCTAssertEqual(report.findings[0].fix?.steps?.first?.code, "brew install openssl")
    }

    func test_a_report_without_findings_decodes() throws {
        let json = """
        {"tool":"pq-doctor","schema_version":"1.1","counts":{"pq":1,"partial":0,"not_pq":0,"unknown":0,"info":0,"total":1}}
        """

        let report = try JSONDecoder().decode(PqReport.self, from: Data(json.utf8))

        XCTAssertEqual(report.readiness, "ready")
        XCTAssertTrue(report.findings.isEmpty)
    }
}
