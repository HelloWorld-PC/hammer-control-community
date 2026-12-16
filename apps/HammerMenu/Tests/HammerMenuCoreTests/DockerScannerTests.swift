import XCTest

@testable import HammerMenuCore

final class DockerScannerTests: XCTestCase {
    func testDockerSizesAreParsedToBytes() {
        XCTAssertEqual(DockerScanner.bytes(from: "34.03GB"), 34_030_000_000)
        XCTAssertEqual(DockerScanner.bytes(from: "512MB"), 512_000_000)
        XCTAssertEqual(DockerScanner.bytes(from: "1.2kB"), 1_200)
        XCTAssertEqual(DockerScanner.bytes(from: "0B"), 0)
        XCTAssertEqual(DockerScanner.bytes(from: "2B (virtual 100MB)"), 2)
    }

    func testImagesAreParsed() throws {
        let resources = DockerScanner.imageResources(from: [
            #"{"ID":"sha256:abc","Repository":"nginx","Tag":"latest","Size":"187MB","CreatedSince":"2 days ago"}"#,
            #"{"ID":"sha256:def","Repository":"<none>","Tag":"<none>","Size":"12MB","CreatedSince":"3 weeks ago"}"#,
        ])

        XCTAssertEqual(resources.count, 2)
        XCTAssertEqual(resources[0].title, "nginx:latest")
        XCTAssertEqual(resources[0].bytes, 187_000_000)
        XCTAssertEqual(resources[0].kind, .image)
        XCTAssertTrue(resources[1].isDangling)
    }

    func testContainersAreParsedAndRunningOnesAreMarked() throws {
        let resources = DockerScanner.containerResources(from: [
            #"{"ID":"abc","Names":"web","Image":"nginx:latest","State":"exited","Status":"Exited (0) 2 days ago","Size":"2B (virtual 187MB)"}"#,
            #"{"ID":"def","Names":"db","Image":"postgres:17","State":"running","Status":"Up 3 hours","Size":"0B"}"#,
        ])

        XCTAssertEqual(resources[0].title, "web")
        XCTAssertEqual(resources[0].bytes, 2)
        XCTAssertFalse(resources[0].isRunning)
        XCTAssertTrue(resources[1].isRunning)
    }

    func testVolumesAreParsed() throws {
        let resources = DockerScanner.volumeResources(from: [
            #"{"Name":"pgdata","Driver":"local"}"#,
        ])

        XCTAssertEqual(resources[0].title, "pgdata")
        XCTAssertEqual(resources[0].bytes, 0)
        XCTAssertTrue(resources[0].subtitle.contains("size unavailable"))
    }

    func testBuildCacheComesFromTheSummary() throws {
        let resources = DockerScanner.summaryResources(from: [
            #"{"Type":"Images","TotalCount":"3","Size":"1GB","Reclaimable":"500MB"}"#,
            #"{"Type":"Build Cache","TotalCount":"1","Size":"1.2GB","Reclaimable":"1GB"}"#,
        ])

        XCTAssertEqual(resources.count, 1)
        XCTAssertEqual(resources[0].kind, .buildCache)
        XCTAssertEqual(resources[0].bytes, 1_000_000_000)
    }
}
