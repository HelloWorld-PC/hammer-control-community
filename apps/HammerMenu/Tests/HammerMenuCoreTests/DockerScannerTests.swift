import XCTest

@testable import HammerMenuCore

final class DockerScannerTests: XCTestCase {
    func testDockerSizesAreParsedToBytes() {
        XCTAssertEqual(DockerScanner.bytes(from: "34.03GB"), 34_030_000_000)
        XCTAssertEqual(DockerScanner.bytes(from: "512MB"), 512_000_000)
        XCTAssertEqual(DockerScanner.bytes(from: "1.2kB"), 1_200)
        XCTAssertEqual(DockerScanner.bytes(from: "0B"), 0)
        XCTAssertEqual(DockerScanner.bytes(from: "2B (virtual 100MB)"), 2)
        XCTAssertEqual(DockerScanner.bytes(from: "N/A"), 0)
    }

    func testImagesAreParsed() throws {
        let resources = DockerScanner.imageResources(
            from: [
                #"{"ID":"sha256:abc","Repository":"nginx","Tag":"latest","Size":"187MB","CreatedSince":"2 days ago"}"#,
                #"{"ID":"sha256:def","Repository":"<none>","Tag":"<none>","Size":"12MB","CreatedSince":"3 weeks ago"}"#,
            ],
            projects: ["sha256:abc": "shop"]
        )

        XCTAssertEqual(resources.count, 2)
        XCTAssertEqual(resources[0].title, "nginx:latest")
        XCTAssertEqual(resources[0].bytes, 187_000_000)
        XCTAssertEqual(resources[0].kind, .image)
        XCTAssertEqual(resources[0].projectName, "shop")
        XCTAssertTrue(resources[1].isDangling)
        XCTAssertEqual(resources[1].projectName, "Standalone")
    }

    func testContainersCarryTheirComposeProjectAndService() throws {
        let resources = DockerScanner.containerResources(from: [
            #"{"ID":"abcdef1234567890","Names":"shop-web-1","Image":"shop-web","State":"exited","Status":"Exited (0) 2 days ago","Size":"2B (virtual 187MB)","Labels":"com.docker.compose.project=shop,com.docker.compose.service=web"}"#,
            #"{"ID":"fedcba9876543210","Names":"db","Image":"postgres:17","State":"running","Status":"Up 3 hours","Size":"0B","Labels":""}"#,
        ])

        XCTAssertEqual(resources[0].id, "abcdef123456")
        XCTAssertEqual(resources[0].projectName, "shop")
        XCTAssertEqual(resources[0].service, "web")
        XCTAssertEqual(resources[0].bytes, 2)
        XCTAssertFalse(resources[0].isRunning)
        XCTAssertTrue(resources[1].isRunning)
        XCTAssertEqual(resources[1].projectName, "Standalone")
    }

    func testVolumesCarryProjectAndLinks() throws {
        let resources = DockerScanner.volumeResources(from: [
            #"{"Name":"shop_node_modules","Driver":"local","Links":"1","Size":"244.8MB","Labels":"com.docker.compose.project=shop"}"#,
        ])

        XCTAssertEqual(resources[0].title, "shop_node_modules")
        XCTAssertEqual(resources[0].bytes, 244_800_000)
        XCTAssertEqual(resources[0].projectName, "shop")
        XCTAssertTrue(resources[0].subtitle.contains("1 container"))
    }

    func testBuildCacheIsAggregatedAndSkipsInUseRecords() throws {
        let resources = DockerScanner.summaryResources(from: [
            #"{"Type":"Images","Size":"1GB","Reclaimable":"500MB"}"#,
            #"{"ID":"a","InUse":"false","Size":"700MB"}"#,
            #"{"ID":"b","InUse":"false","Size":"300MB"}"#,
            #"{"ID":"c","InUse":"true","Size":"5GB"}"#,
        ])

        XCTAssertEqual(resources.count, 1)
        XCTAssertEqual(resources[0].kind, .buildCache)
        XCTAssertEqual(resources[0].bytes, 1_000_000_000)
        XCTAssertEqual(resources[0].projectName, "Build cache")
        XCTAssertTrue(resources[0].subtitle.contains("2 reclaimable"))
        XCTAssertTrue(resources[0].subtitle.contains("1 in use"))
    }

    func testSystemDFDocumentIsGroupedByProject() throws {
        let document = """
        {
          "Images": [
            {"ID": "sha256:aaa", "Repository": "shop-web", "Tag": "latest", "Size": "1.2GB", "CreatedSince": "3 days ago"}
          ],
          "Containers": [
            {"ID": "abc123456789", "Names": "shop-web-1", "Image": "shop-web", "State": "running", "Status": "Up 2 hours", "Size": "0B", "Labels": "com.docker.compose.project=shop,com.docker.compose.service=web"},
            {"ID": "def123456789", "Names": "scratch", "Image": "alpine", "State": "exited", "Status": "Exited (0) 4 days ago", "Size": "1MB", "Labels": ""}
          ],
          "Volumes": [
            {"Name": "shop_data", "Driver": "local", "Links": "1", "Size": "512MB", "Labels": "com.docker.compose.project=shop"}
          ],
          "BuildCache": [
            {"ID": "x", "InUse": "false", "Size": "256MB"}
          ]
        }
        """

        let resources = DockerScanner.resources(
            fromSystemDF: document,
            imageProjects: ["sha256:aaa": "shop"]
        )
        let scan = DockerScan(available: true, resources: resources, error: nil)
        let projects = scan.projects

        XCTAssertEqual(resources.count, 5)
        XCTAssertEqual(projects.map(\.name), ["shop", "Standalone", "Build cache"])
        XCTAssertEqual(projects[0].bytes, 1_712_000_000)
        XCTAssertEqual(projects[0].runningCount, 1)
        XCTAssertEqual(projects[0].count(of: .image), 1)
        XCTAssertEqual(projects[0].count(of: .container), 1)
        XCTAssertEqual(projects[0].count(of: .volume), 1)
        XCTAssertTrue(projects[2].containsOnlyBuildCache)
    }

    func testImageInspectMapReadsProjectAndService() throws {
        let map = DockerScanner.imageInspectMap(from: """
        sha256:aaa|shop|web
        sha256:bbb|<no value>|<no value>
        sha256:ccc|shop|
        """)

        XCTAssertEqual(map.projects["sha256:aaa"], "shop")
        XCTAssertEqual(map.services["sha256:aaa"], "web")
        XCTAssertNil(map.projects["sha256:bbb"])
        XCTAssertEqual(map.projects["sha256:ccc"], "shop")
    }
}
