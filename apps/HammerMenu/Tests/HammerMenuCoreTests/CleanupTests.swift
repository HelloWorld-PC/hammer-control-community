import Foundation
import XCTest

@testable import HammerMenuCore

final class CleanupTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("cleanup-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let home {
            try? FileManager.default.removeItem(at: home)
        }
    }

    func testBlindScanTakesOldCacheFilesAndLeavesRecentOnes() throws {
        let oldCache = home.appendingPathComponent("Library/Caches/com.example.old")
        let newCache = home.appendingPathComponent("Library/Caches/com.example.new")
        try write(oldCache.appendingPathComponent("old.bin"), bytes: 8192, age: 30 * 86_400)
        try write(oldCache.appendingPathComponent("fresh.bin"), bytes: 8192, age: 3_600)
        try write(newCache.appendingPathComponent("fresh.bin"), bytes: 8192, age: 3_600)

        let scan = CleanupScanner(home: home).scan(preset: .blind)
        let caches = try XCTUnwrap(scan.category("caches"))

        XCTAssertEqual(caches.items.count, 1)
        XCTAssertEqual(caches.items[0].title, "com.example.old")
        XCTAssertEqual(caches.items[0].targets.count, 1)
        XCTAssertEqual(caches.items[0].targets[0].lastPathComponent, "old.bin")
        XCTAssertGreaterThan(caches.items[0].bytes, 0)
    }

    func testBlindScanNeverIncludesTrashOrArchives() throws {
        try write(home.appendingPathComponent(".Trash/old.txt"), bytes: 4096, age: 30 * 86_400)
        try write(
            home.appendingPathComponent("Library/Developer/Xcode/Archives/2024/old.xcarchive/Info.plist"),
            bytes: 4096,
            age: 30 * 86_400
        )

        let scan = CleanupScanner(home: home).scan(preset: .blind)
        let ids = Set(scan.categories.map(\.id))

        XCTAssertFalse(ids.contains("trash"))
        XCTAssertFalse(ids.contains("archives"))
    }

    func testManualScanIncludesTrashAndRecentFiles() throws {
        try write(home.appendingPathComponent(".Trash/old.txt"), bytes: 4096, age: 30 * 86_400)
        try write(
            home.appendingPathComponent("Library/Caches/com.example.new/fresh.bin"),
            bytes: 4096,
            age: 3_600
        )

        let scan = CleanupScanner(home: home).scan(preset: .manual)
        let trash = try XCTUnwrap(scan.category("trash"))
        let caches = try XCTUnwrap(scan.category("caches"))

        XCTAssertEqual(trash.items.map(\.title), ["old.txt"])
        XCTAssertEqual(caches.items.map(\.title), ["com.example.new"])
    }

    func testCleaningRemovesOnlyTheScannedTargets() throws {
        let cache = home.appendingPathComponent("Library/Caches/com.example.old")
        let oldFile = cache.appendingPathComponent("old.bin")
        let freshFile = cache.appendingPathComponent("fresh.bin")
        try write(oldFile, bytes: 8192, age: 30 * 86_400)
        try write(freshFile, bytes: 8192, age: 3_600)

        let scanner = CleanupScanner(home: home)
        let item = try XCTUnwrap(scanner.scan(preset: .blind).category("caches")?.items.first)
        let result = scanner.clean([item])

        XCTAssertFalse(FileManager.default.fileExists(atPath: oldFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: freshFile.path))
        XCTAssertEqual(result.removedCount, 1)
        XCTAssertEqual(result.failedCount, 0)
        XCTAssertGreaterThan(result.removedBytes, 0)
    }

    func testCleaningRefusesPathsOutsideTheHomeFolder() throws {
        let outside = FileManager.default.temporaryDirectory
            .appendingPathComponent("cleanup-outside-\(UUID().uuidString).txt")
        try Data(repeating: 1, count: 32).write(to: outside)
        defer { try? FileManager.default.removeItem(at: outside) }

        let item = CleanupItem(
            id: outside.path,
            title: outside.lastPathComponent,
            url: outside,
            bytes: 32,
            targets: [outside]
        )

        let result = CleanupScanner(home: home).clean([item])

        XCTAssertTrue(FileManager.default.fileExists(atPath: outside.path))
        XCTAssertEqual(result.removedCount, 0)
        XCTAssertEqual(result.failedCount, 1)
    }

    func testManualScanFindsNodeModulesUnderDevelopment() throws {
        try write(
            home.appendingPathComponent("Development/my-app/node_modules/left-pad/index.js"),
            bytes: 4096,
            age: 0
        )
        try write(
            home.appendingPathComponent("Development/my-app/src/index.js"),
            bytes: 1024,
            age: 0
        )

        let scan = CleanupScanner(home: home).scan(preset: .manual)
        let modules = try XCTUnwrap(scan.category("node-modules"))

        XCTAssertEqual(modules.items.count, 1)
        XCTAssertEqual(modules.items[0].title, "my-app/node_modules")
        XCTAssertGreaterThan(modules.items[0].bytes, 0)
    }

    func testManualScanFindsSimulatorDevicesRuntimesAndDocker() throws {
        let device = home.appendingPathComponent("Library/Developer/CoreSimulator/Devices/ABC-123")
        try FileManager.default.createDirectory(at: device, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "name": "iPhone 15",
            "runtime": "com.apple.CoreSimulator.SimRuntime.iOS-17-2",
        ]
        let data = try PropertyListSerialization.data(
            fromPropertyList: plist,
            format: .xml,
            options: 0
        )
        try data.write(to: device.appendingPathComponent("device.plist"))
        try write(device.appendingPathComponent("data/disk.img"), bytes: 8192, age: 0)

        try write(
            home.appendingPathComponent(
                "Library/Developer/CoreSimulator/Profiles/Runtimes/iOS 17.2.simruntime/Contents/Info.plist"
            ),
            bytes: 4096,
            age: 0
        )
        try write(
            home.appendingPathComponent(
                "Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"
            ),
            bytes: 16384,
            age: 0
        )

        let scan = CleanupScanner(home: home).scan(preset: .manual)

        let devices = try XCTUnwrap(scan.category("simulator-devices"))
        XCTAssertEqual(devices.items.first?.title, "iPhone 15 · iOS 17 2")

        let runtimes = try XCTUnwrap(scan.category("simulator-runtimes"))
        XCTAssertEqual(runtimes.items.first?.title, "iOS 17.2.simruntime")

        let docker = try XCTUnwrap(scan.category("docker"))
        XCTAssertEqual(docker.items.first?.title, "Docker disk image")
    }

    func testPackageCachesIncludeGradleAndMaven() throws {
        try write(
            home.appendingPathComponent(".gradle/caches/modules/file.bin"),
            bytes: 4096,
            age: 0
        )
        try write(
            home.appendingPathComponent(".m2/repository/org/example/artifact.jar"),
            bytes: 4096,
            age: 0
        )

        let scan = CleanupScanner(home: home).scan(preset: .blind)
        let caches = try XCTUnwrap(scan.category("package-caches"))

        XCTAssertTrue(caches.items.contains { $0.id.contains(".gradle/caches") })
        XCTAssertTrue(caches.items.contains { $0.id.contains(".m2/repository") })
    }

    func testManualCategoriesAreGrouped() throws {
        try write(
            home.appendingPathComponent("Library/Caches/com.example/cache.bin"),
            bytes: 4096,
            age: 0
        )
        try write(
            home.appendingPathComponent("Development/app/node_modules/pkg/index.js"),
            bytes: 4096,
            age: 0
        )
        try write(home.appendingPathComponent(".Trash/old.txt"), bytes: 4096, age: 0)

        let scan = CleanupScanner(home: home).scan(preset: .manual)

        XCTAssertEqual(scan.category("caches")?.group, .system)
        XCTAssertEqual(scan.category("node-modules")?.group, .developer)
        XCTAssertEqual(scan.category("trash")?.group, .trash)
    }

    func testManualCategoriesDoNotOverlap() throws {
        let files = [
            "Library/Caches/com.example/cache.bin",
            "Library/Caches/Homebrew/downloads/bottle.tar.gz",
            "Library/Logs/app.log",
            "Library/Developer/Xcode/DerivedData/App/Build/file.o",
            "Library/Developer/Xcode/Archives/2024/App.xcarchive/Info.plist",
            "Library/Developer/Xcode/iOS DeviceSupport/17.2/Symbols/file",
            "Library/Developer/CoreSimulator/Devices/UUID/data/disk.img",
            "Library/Developer/CoreSimulator/Profiles/Runtimes/iOS 17.2.simruntime/Contents/Info.plist",
            "Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw",
            "Development/app/node_modules/pkg/index.js",
            ".gradle/caches/modules/file.bin",
            ".m2/repository/org/example/artifact.jar",
            ".Trash/old.txt",
        ]

        for path in files {
            try write(home.appendingPathComponent(path), bytes: 4096, age: 0)
        }

        let scan = CleanupScanner(home: home).scan(preset: .manual)
        var targets: [String] = []

        for category in scan.categories {
            for item in category.items {
                for target in item.targets {
                    let path = target.standardizedFileURL.path

                    for existing in targets {
                        XCTAssertFalse(
                            path == existing
                                || path.hasPrefix(existing + "/")
                                || existing.hasPrefix(path + "/"),
                            "\(category.id) overlaps \(existing)"
                        )
                    }

                    targets.append(path)
                }
            }
        }
    }

    func testBlindScanFindsOldOpenCodeWorkspaces() throws {
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("cleanup-opencode-\(UUID().uuidString)", isDirectory: true)
        let oldWorkspace = temporary.appendingPathComponent("opencode/hca-old", isDirectory: true)
        let freshWorkspace = temporary.appendingPathComponent("opencode/hca-fresh", isDirectory: true)

        try write(oldWorkspace.appendingPathComponent("files/build.log"), bytes: 8192, age: 10 * 86_400)
        try write(freshWorkspace.appendingPathComponent("files/build.log"), bytes: 8192, age: 60)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-10 * 86_400)],
            ofItemAtPath: oldWorkspace.path
        )
        defer { try? FileManager.default.removeItem(at: temporary) }

        let scan = CleanupScanner(home: home, temporary: temporary).scan(preset: .blind)
        let category = try XCTUnwrap(scan.category("opencode-temp"))

        XCTAssertEqual(category.items.map(\.title), ["hca-old"])
        XCTAssertGreaterThan(category.items[0].bytes, 0)
    }

    func testCleaningOpenCodeWorkspacesIsAllowedOutsideHome() throws {
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("cleanup-opencode-\(UUID().uuidString)", isDirectory: true)
        let workspace = temporary.appendingPathComponent("opencode/hca-old", isDirectory: true)

        try write(workspace.appendingPathComponent("files/build.log"), bytes: 8192, age: 10 * 86_400)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-10 * 86_400)],
            ofItemAtPath: workspace.path
        )
        defer { try? FileManager.default.removeItem(at: temporary) }

        let scanner = CleanupScanner(home: home, temporary: temporary)
        let item = try XCTUnwrap(scanner.scan(preset: .blind).category("opencode-temp")?.items.first)
        let result = scanner.clean([item])

        XCTAssertFalse(FileManager.default.fileExists(atPath: workspace.path))
        XCTAssertEqual(result.removedCount, 1)
        XCTAssertEqual(result.failedCount, 0)
    }

    func testManualScanFindsRustTargetFolders() throws {
        let target = home.appendingPathComponent("Development/my-app/target")
        try write(target.appendingPathComponent(".rustc_info.json"), bytes: 64, age: 0)
        try write(target.appendingPathComponent("debug/app"), bytes: 8192, age: 0)
        try write(home.appendingPathComponent("Development/my-app/src/main.rs"), bytes: 1024, age: 0)

        let scan = CleanupScanner(home: home).scan(preset: .manual)
        let category = try XCTUnwrap(scan.category("rust-targets"))

        XCTAssertEqual(category.items.count, 1)
        XCTAssertEqual(category.items[0].title, "my-app/target")
        XCTAssertGreaterThan(category.items[0].bytes, 0)
    }

    func testBlindScanDoesNotIncludeRustTargets() throws {
        let target = home.appendingPathComponent("Development/my-app/target")
        try write(target.appendingPathComponent(".rustc_info.json"), bytes: 64, age: 0)
        try write(target.appendingPathComponent("debug/app"), bytes: 8192, age: 0)

        let scan = CleanupScanner(home: home).scan(preset: .blind)

        XCTAssertNil(scan.category("rust-targets"))
    }

    func testManualScanKeepsTheNewestJetBrainsBuildPerChannel() throws {
        let apps = home.appendingPathComponent(
            "Library/Application Support/JetBrains/Toolbox/apps"
        )

        try write(
            apps.appendingPathComponent("PhpStorm/ch-1/222.4459.28/PhpStorm.app/data.bin"),
            bytes: 8192,
            age: 0
        )
        try write(
            apps.appendingPathComponent("PhpStorm/ch-1/222.4554.13/PhpStorm.app/data.bin"),
            bytes: 8192,
            age: 0
        )
        try write(
            apps.appendingPathComponent("datagrip/ch-0/223.8214.62/DataGrip.app/data.bin"),
            bytes: 4096,
            age: 0
        )
        try write(
            apps.appendingPathComponent("datagrip/ch-0/223.8617.3/DataGrip.app/data.bin"),
            bytes: 4096,
            age: 0
        )
        try write(
            apps.appendingPathComponent("WebStorm/ch-1/222.4554.10/WebStorm.app/data.bin"),
            bytes: 4096,
            age: 0
        )
        try write(
            apps.appendingPathComponent("Toolbox/self/2.4.1.30000/JetBrains Toolbox.app/data.bin"),
            bytes: 2048,
            age: 0
        )
        try write(
            apps.appendingPathComponent("Toolbox/self/2.4.2.32922/JetBrains Toolbox.app/data.bin"),
            bytes: 2048,
            age: 0
        )

        let scan = CleanupScanner(home: home).scan(preset: .manual)
        let category = try XCTUnwrap(scan.category("jetbrains-old"))
        let titles = Set(category.items.map(\.title))

        XCTAssertEqual(
            titles,
            ["PhpStorm 222.4459.28", "DataGrip 223.8214.62", "JetBrains Toolbox 2.4.1.30000"]
        )
        XCTAssertFalse(titles.contains("PhpStorm 222.4554.13"))
        XCTAssertFalse(titles.contains("DataGrip 223.8617.3"))
        XCTAssertFalse(titles.contains("WebStorm 222.4554.10"))
    }

    func testJetBrainsCleanupRemovesOnlyTheOldBuild() throws {
        let apps = home.appendingPathComponent(
            "Library/Application Support/JetBrains/Toolbox/apps"
        )
        let oldBuild = apps.appendingPathComponent("PhpStorm/ch-1/222.4459.28")
        let newBuild = apps.appendingPathComponent("PhpStorm/ch-1/222.4554.13")

        try write(oldBuild.appendingPathComponent("PhpStorm.app/data.bin"), bytes: 8192, age: 0)
        try write(newBuild.appendingPathComponent("PhpStorm.app/data.bin"), bytes: 8192, age: 0)

        let scanner = CleanupScanner(home: home)
        let item = try XCTUnwrap(scanner.scan(preset: .manual).category("jetbrains-old")?.items.first)
        let result = scanner.clean([item])

        XCTAssertFalse(FileManager.default.fileExists(atPath: oldBuild.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: newBuild.path))
        XCTAssertEqual(result.removedCount, 1)
        XCTAssertEqual(result.failedCount, 0)
    }

    func testManualScanKeepsTheDefaultAndNewestNodeVersions() throws {
        for version in ["v18.18.0", "v20.11.1", "v20.20.2", "v22.22.2"] {
            try write(
                home.appendingPathComponent(".nvm/versions/node/\(version)/bin/node"),
                bytes: 4096,
                age: 0
            )
        }
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent(".nvm/alias"),
            withIntermediateDirectories: true
        )
        try "20".write(
            to: home.appendingPathComponent(".nvm/alias/default"),
            atomically: true,
            encoding: .utf8
        )

        let scan = CleanupScanner(home: home).scan(preset: .manual)
        let category = try XCTUnwrap(scan.category("node-versions"))

        XCTAssertEqual(category.items.map(\.title), ["Node 18.18.0"])
    }

    func testManualScanKeepsChannelsAndNewestRustToolchain() throws {
        for toolchain in [
            "1.85-aarch64-apple-darwin",
            "1.88.0-aarch64-apple-darwin",
            "nightly-aarch64-apple-darwin",
            "stable-aarch64-apple-darwin",
        ] {
            try write(
                home.appendingPathComponent(".rustup/toolchains/\(toolchain)/bin/rustc"),
                bytes: 4096,
                age: 0
            )
        }
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent(".rustup"),
            withIntermediateDirectories: true
        )
        try "default_toolchain = \"stable-aarch64-apple-darwin\"\n".write(
            to: home.appendingPathComponent(".rustup/settings.toml"),
            atomically: true,
            encoding: .utf8
        )

        let scan = CleanupScanner(home: home).scan(preset: .manual)
        let category = try XCTUnwrap(scan.category("rust-toolchains"))

        XCTAssertEqual(category.items.map(\.title), ["Rust 1.85"])
    }

    func testManualScanFindsLargePodcastDownloadsOnly() throws {
        let podcasts = home.appendingPathComponent(
            "Library/Group Containers/243LU875E5.groups.com.apple.podcasts"
        )
        try write(
            podcasts.appendingPathComponent("Library/Cache/Assets/episode.mp3"),
            bytes: 12_000_000,
            age: 0
        )
        try write(
            podcasts.appendingPathComponent("Library/Cache/Assets/preview.m4a"),
            bytes: 1_000_000,
            age: 0
        )

        let scan = CleanupScanner(home: home).scan(preset: .manual)
        let category = try XCTUnwrap(scan.category("podcast-downloads"))
        let titles = category.items.map(\.title)

        XCTAssertEqual(titles.count, 1)
        XCTAssertTrue(titles[0].hasSuffix("episode.mp3"))
    }

    func testManualScanFindsClaudeSandbox() throws {
        try write(
            home.appendingPathComponent(
                "Library/Application Support/Claude/vm_bundles/claudevm.bundle/disk.img"
            ),
            bytes: 8192,
            age: 0
        )

        let scan = CleanupScanner(home: home).scan(preset: .manual)
        let category = try XCTUnwrap(scan.category("claude-vm"))

        XCTAssertEqual(category.items.map(\.title), ["claudevm.bundle"])
    }

    func testDiskSpaceReportsCapacity() throws {
        let space = try XCTUnwrap(DiskSpace.current())

        XCTAssertGreaterThan(space.totalBytes, 0)
        XCTAssertGreaterThanOrEqual(space.freeBytes, 0)
    }

    func testByteFormatting() {
        XCTAssertEqual(Format.bytes(0), "0 MB")
        XCTAssertFalse(Format.bytes(5_000_000).isEmpty)
    }

    private func write(_ url: URL, bytes: Int, age: TimeInterval) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(repeating: 7, count: bytes).write(to: url)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-age)],
            ofItemAtPath: url.path
        )
    }
}
