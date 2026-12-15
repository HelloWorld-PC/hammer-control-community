import Foundation
import XCTest

@testable import HammerMenuCore

final class StartupItemsTests: XCTestCase {
    private var home: URL!
    private var agents: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("startup-tests-\(UUID().uuidString)", isDirectory: true)
        agents = home.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let home {
            try? FileManager.default.removeItem(at: home)
        }
    }

    func testReaderFindsAUserAgent() throws {
        try writeAgent(
            name: "com.example.agent",
            label: "com.example.agent",
            program: "/Applications/Example.app/Contents/MacOS/Example",
            runAtLoad: true,
            keepAlive: true
        )

        let items = StartupItemsReader(
            home: home,
            disabledLabels: [],
            roots: [(agents, .userAgent)]
        ).items()

        let item = try XCTUnwrap(items.first)
        XCTAssertEqual(item.label, "com.example.agent")
        XCTAssertEqual(item.scope, .userAgent)
        XCTAssertEqual(item.program, "/Applications/Example.app/Contents/MacOS/Example")
        XCTAssertTrue(item.isEnabled)
        XCTAssertTrue(item.runAtLoad)
        XCTAssertTrue(item.keepAlive)
    }

    func testDisabledLabelsTurnAnItemOff() throws {
        try writeAgent(
            name: "com.example.agent",
            label: "com.example.agent",
            program: "/bin/true",
            runAtLoad: true,
            keepAlive: false
        )

        let items = StartupItemsReader(
            home: home,
            disabledLabels: ["com.example.agent"],
            roots: [(agents, .userAgent)]
        ).items()

        XCTAssertEqual(items.first?.isEnabled, false)
    }

    func testAppleItemsAreMarked() throws {
        try writeAgent(
            name: "com.apple.example",
            label: "com.apple.example",
            program: "/usr/libexec/example",
            runAtLoad: true,
            keepAlive: false
        )

        let items = StartupItemsReader(
            home: home,
            disabledLabels: [],
            roots: [(agents, .appleAgent)]
        ).items()

        XCTAssertEqual(items.first?.scope.isApple, true)
        XCTAssertEqual(items.first?.scope.isUserLevel, false)
    }

    func testParseDisabledReadsTheLaunchctlOutput() {
        let output = """
        disabled services = {
            "com.example.agent" => true
            "com.example.other" => false
            "com.example.third" => true
        }
        """

        XCTAssertEqual(
            StartupItemsReader.parseDisabled(output),
            ["com.example.agent", "com.example.third"]
        )
    }

    func testTheControllerRefusesSystemItems() throws {
        try writeAgent(
            name: "com.example.daemon",
            label: "com.example.daemon",
            program: "/usr/local/bin/example",
            runAtLoad: true,
            keepAlive: false
        )

        let item = try XCTUnwrap(
            StartupItemsReader(
                home: home,
                disabledLabels: [],
                roots: [(agents, .systemDaemon)]
            ).items().first
        )

        XCTAssertFalse(StartupItemsController().setEnabled(item, enabled: false))
    }

    private func writeAgent(
        name: String,
        label: String,
        program: String,
        runAtLoad: Bool,
        keepAlive: Bool
    ) throws {
        let plist: [String: Any] = [
            "Label": label,
            "Program": program,
            "RunAtLoad": runAtLoad,
            "KeepAlive": keepAlive,
        ]
        let data = try PropertySerialization.data(fromPropertyList: plist)
        try data.write(to: agents.appendingPathComponent("\(name).plist"))
    }
}

private enum PropertySerialization {
    static func data(fromPropertyList value: [String: Any]) throws -> Data {
        try PropertyListSerialization.data(
            fromPropertyList: value,
            format: .xml,
            options: 0
        )
    }
}
