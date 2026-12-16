import Foundation
import XCTest

@testable import HammerMenuCore

final class LargeFilesTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("large-files-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let home {
            try? FileManager.default.removeItem(at: home)
        }
    }

    func testThresholdLabelsUseBinarySizes() {
        XCTAssertEqual(LargeFileScanner.thresholds.count, 4)
        XCTAssertEqual(LargeFileScanner.thresholdLabel(512 * 1024 * 1024), "512 MB")
        XCTAssertEqual(LargeFileScanner.thresholdLabel(1024 * 1024 * 1024), "1 GB")
        XCTAssertEqual(LargeFileScanner.thresholdLabel(2 * 1024 * 1024 * 1024), "2 GB")
        XCTAssertEqual(LargeFileScanner.thresholdLabel(5 * 1024 * 1024 * 1024), "5 GB")
    }

    func testScanFindsOnlyFilesAboveTheThresholdOutsideCleanupFolders() throws {
        try write(home.appendingPathComponent("Downloads/movie.mov"), bytes: 2 * 1024 * 1024)
        try write(home.appendingPathComponent("Downloads/notes.txt"), bytes: 1024)
        try write(home.appendingPathComponent("Library/big-cache.bin"), bytes: 2 * 1024 * 1024)
        try write(home.appendingPathComponent("Applications/Big.app/data.bin"), bytes: 2 * 1024 * 1024)

        let scan = LargeFileScanner(home: home).scan(minimumBytes: 1024 * 1024)

        XCTAssertEqual(scan.files.map(\.name), ["movie.mov"])
        XCTAssertEqual(scan.files.first?.kind, .video)
        XCTAssertGreaterThan(scan.bytes, 0)
    }

    func testScanSortsBySizeAndClassifiesKinds() throws {
        try write(home.appendingPathComponent("Desktop/archive.zip"), bytes: 3 * 1024 * 1024)
        try write(home.appendingPathComponent("Desktop/installer.dmg"), bytes: 5 * 1024 * 1024)
        try write(home.appendingPathComponent("Desktop/report.pdf"), bytes: 2 * 1024 * 1024)

        let scan = LargeFileScanner(home: home).scan(minimumBytes: 1024 * 1024)

        XCTAssertEqual(scan.files.map(\.name), ["installer.dmg", "archive.zip", "report.pdf"])
        XCTAssertEqual(scan.files.map(\.kind), [.diskImage, .archive, .document])
        XCTAssertEqual(scan.bytes(for: .archive), 3 * 1024 * 1024)
    }

    func testRemovingFilesDeletesThemAndReportsBytes() throws {
        let movie = home.appendingPathComponent("Downloads/movie.mov")
        let keep = home.appendingPathComponent("Downloads/notes.txt")
        try write(movie, bytes: 2 * 1024 * 1024)
        try write(keep, bytes: 1024)

        let scanner = LargeFileScanner(home: home)
        let scan = scanner.scan(minimumBytes: 1024 * 1024)
        let result = scanner.remove(scan.files)

        XCTAssertFalse(FileManager.default.fileExists(atPath: movie.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: keep.path))
        XCTAssertEqual(result.removedCount, 1)
        XCTAssertEqual(result.failedCount, 0)
        XCTAssertGreaterThan(result.removedBytes, 0)
    }

    func testRemovingRefusesPathsOutsideTheHomeFolder() throws {
        let outside = FileManager.default.temporaryDirectory
            .appendingPathComponent("large-file-outside-\(UUID().uuidString).bin")
        try Data(repeating: 1, count: 64).write(to: outside)
        defer { try? FileManager.default.removeItem(at: outside) }

        let file = LargeFile(
            id: outside.path,
            url: outside,
            bytes: 64,
            modifiedAt: nil,
            kind: .other
        )

        let result = LargeFileScanner(home: home).remove([file])

        XCTAssertTrue(FileManager.default.fileExists(atPath: outside.path))
        XCTAssertEqual(result.removedCount, 0)
        XCTAssertEqual(result.failedCount, 1)
    }

    private func write(_ url: URL, bytes: Int) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(repeating: 7, count: bytes).write(to: url)
    }
}
