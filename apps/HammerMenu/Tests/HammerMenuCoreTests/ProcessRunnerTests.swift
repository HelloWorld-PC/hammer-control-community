import XCTest
@testable import HammerMenuCore

final class ProcessRunnerTests: XCTestCase {
    func test_runs_a_command_and_captures_stdout() async {
        let result = await ProcessRunner.run(
            executable: "/bin/echo",
            arguments: ["hello"],
            timeout: 5
        )

        switch result {
        case .success(let output):
            XCTAssertEqual(output.exitCode, 0)
            XCTAssertTrue(output.stdout.contains("hello"))
        case .failure(let error):
            XCTFail("Expected success, got \(error)")
        }
    }

    func test_reports_stderr_and_exit_code() async {
        let result = await ProcessRunner.run(
            executable: "/bin/sh",
            arguments: ["-c", "echo oops >&2; exit 7"],
            timeout: 5
        )

        switch result {
        case .success:
            XCTFail("Expected a failure")
        case .failure(let error):
            guard case .nonZero(let code, let detail) = error else {
                XCTFail("Expected nonZero, got \(error)")
                return
            }

            XCTAssertEqual(code, 7)
            XCTAssertTrue(detail.contains("oops"))
        }
    }

    func test_times_out_a_slow_command() async {
        let result = await ProcessRunner.run(
            executable: "/bin/sleep",
            arguments: ["2"],
            timeout: 0.1
        )

        switch result {
        case .success:
            XCTFail("Expected a timeout")
        case .failure(let error):
            guard case .timedOut = error else {
                XCTFail("Expected timedOut, got \(error)")
                return
            }
        }
    }
}
