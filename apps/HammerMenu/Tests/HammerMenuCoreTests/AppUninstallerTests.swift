import Foundation
import XCTest

@testable import HammerMenuCore

final class AppUninstallerTests: XCTestCase {
    private var home: URL!
    private var applications: URL!

    override func setUpWithError() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("uninstaller-tests-\(UUID().uuidString)", isDirectory: true)
        home = root.appendingPathComponent("home", isDirectory: true)
        applications = root.appendingPathComponent("Applications", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: applications, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let home {
            try? FileManager.default.removeItem(at: home.deletingLastPathComponent())
        }
    }

    func testInstalledAppsReadsTheBundleMetadata() throws {
        try makeApp(named: "Example", bundleID: "com.example.app", version: "1.2.3")

        let apps = AppUninstaller(home: home, applicationRoots: [applications]).installedApps()
        let app = try XCTUnwrap(apps.first)

        XCTAssertEqual(app.name, "Example")
        XCTAssertEqual(app.bundleID, "com.example.app")
        XCTAssertEqual(app.version, "1.2.3")
        XCTAssertFalse(app.isSystem)
        XCTAssertGreaterThan(app.bytes, 0)
    }

    func testSystemAppsAreMarked() throws {
        try makeApp(named: "System", bundleID: "com.apple.System", version: "1.0")

        let apps = AppUninstaller(home: home, applicationRoots: [applications]).installedApps()

        XCTAssertEqual(apps.first?.isSystem, true)
    }

    func testThePlanFindsMatchingLeftoversOnly() throws {
        try makeApp(named: "Example", bundleID: "com.example.app", version: "1.2.3")
        try write(home.appendingPathComponent("Library/Caches/com.example.app/cache.bin"), bytes: 4096)
        try write(home.appendingPathComponent("Library/Preferences/com.example.app.plist"), bytes: 512)
        try write(home.appendingPathComponent("Library/Application Support/Example/data.bin"), bytes: 2048)
        try write(home.appendingPathComponent("Library/Caches/com.other.app/keep.bin"), bytes: 4096)

        let uninstaller = AppUninstaller(home: home, applicationRoots: [applications])
        let app = try XCTUnwrap(uninstaller.installedApps().first)
        let plan = uninstaller.plan(for: app)

        XCTAssertEqual(plan.leftovers.count, 3)
        XCTAssertTrue(plan.leftovers.contains { $0.kind == "Caches" })
        XCTAssertTrue(plan.leftovers.contains { $0.kind == "Preferences" })
        XCTAssertTrue(plan.leftovers.contains { $0.kind == "Application Support" })
        XCTAssertFalse(plan.leftovers.contains { $0.title == "com.other.app" })
        XCTAssertGreaterThan(plan.bytes, app.bytes)
    }

    func testRemovingTheAppAndLeftoversDeletesThem() throws {
        let appURL = try makeApp(named: "Example", bundleID: "com.example.app", version: "1.2.3")
        let cache = home.appendingPathComponent("Library/Caches/com.example.app/cache.bin")
        let unrelated = home.appendingPathComponent("Library/Caches/com.other.app/keep.bin")
        try write(cache, bytes: 4096)
        try write(unrelated, bytes: 4096)

        let uninstaller = AppUninstaller(home: home, applicationRoots: [applications])
        let app = try XCTUnwrap(uninstaller.installedApps().first)
        let plan = uninstaller.plan(for: app)
        let result = uninstaller.remove(app: plan.app, leftovers: plan.leftovers)

        XCTAssertFalse(FileManager.default.fileExists(atPath: appURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unrelated.path))
        XCTAssertEqual(result.removedCount, 2)
        XCTAssertEqual(result.failedCount, 0)
        XCTAssertGreaterThan(result.removedBytes, 0)
    }

    func testRemovingRefusesAnAppOutsideTheApplicationRoots() throws {
        let outside = home.appendingPathComponent("Fake.app", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 64).write(to: outside.appendingPathComponent("file.bin"))

        let app = InstalledApp(
            id: outside.path,
            url: outside,
            name: "Fake",
            bundleID: "com.example.fake",
            version: "1.0",
            bytes: 64,
            isSystem: false
        )

        let result = AppUninstaller(home: home, applicationRoots: [applications])
            .remove(app: app, leftovers: [])

        XCTAssertTrue(FileManager.default.fileExists(atPath: outside.path))
        XCTAssertEqual(result.removedCount, 0)
        XCTAssertEqual(result.failedCount, 1)
    }

    @discardableResult
    private func makeApp(named name: String, bundleID: String, version: String) throws -> URL {
        let app = applications.appendingPathComponent("\(name).app", isDirectory: true)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)

        let plist: [String: Any] = [
            "CFBundleName": name,
            "CFBundleIdentifier": bundleID,
            "CFBundleShortVersionString": version,
        ]
        let data = try PropertyListSerialization.data(
            fromPropertyList: plist,
            format: .xml,
            options: 0
        )
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        try Data(repeating: 7, count: 1024).write(to: contents.appendingPathComponent("binary"))

        return app
    }

    private func write(_ url: URL, bytes: Int) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(repeating: 7, count: bytes).write(to: url)
    }
}
