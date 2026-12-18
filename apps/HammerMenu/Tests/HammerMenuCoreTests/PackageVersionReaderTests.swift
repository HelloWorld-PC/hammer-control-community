import XCTest
@testable import HammerMenuCore

final class PackageVersionReaderTests: XCTestCase {
    #if os(macOS)
    func test_it_reads_a_component_package_version() async throws {
        let fixture = try Fixture()
        let pkg = try await fixture.componentPackage(version: "9.9.9")

        let version = await PackageVersionReader.version(at: pkg)

        XCTAssertEqual(version, "9.9.9")
    }

    func test_it_reads_a_product_archive_version() async throws {
        let fixture = try Fixture()
        let component = try await fixture.componentPackage(version: "9.9.9")
        let product = try await fixture.productArchive(component: component)

        let version = await PackageVersionReader.version(at: product)

        XCTAssertEqual(version, "9.9.9")
    }

    func test_it_returns_nil_for_a_file_that_is_not_a_package() async throws {
        let fixture = try Fixture()
        let file = fixture.root.appendingPathComponent("notes.txt")
        try "not a package".write(to: file, atomically: true, encoding: .utf8)

        let version = await PackageVersionReader.version(at: file)

        XCTAssertNil(version)

        switch await PackageVersionReader.read(at: file) {
        case .success:
            XCTFail("A text file is not a package.")
        case .failure(let failure):
            XCTAssertFalse(failure.detail.isEmpty)
        }
    }

    /// Opt-in check used by the release pipeline: point `HC_TEST_PKG` at the
    /// package that was just built and `HC_TEST_PKG_VERSION` at the version it
    /// must declare.
    func test_it_reads_the_version_of_a_package_from_the_environment() async throws {
        let environment = ProcessInfo.processInfo.environment

        guard let path = environment["HC_TEST_PKG"], !path.isEmpty else {
            throw XCTSkip("HC_TEST_PKG is not set.")
        }

        let expected = environment["HC_TEST_PKG_VERSION"] ?? ""

        let version = await PackageVersionReader.version(at: URL(fileURLWithPath: path))

        XCTAssertEqual(version, expected)
    }

    private struct Fixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("package-version-\(UUID().uuidString)", isDirectory: true)

        init() throws {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        }

        func componentPackage(version: String) async throws -> URL {
            let payload = root.appendingPathComponent("payload", isDirectory: true)
            try FileManager.default.createDirectory(at: payload, withIntermediateDirectories: true)
            try "marker".write(
                to: payload.appendingPathComponent("marker.txt"),
                atomically: true,
                encoding: .utf8
            )

            let pkg = root.appendingPathComponent("component.pkg")

            let result = await ProcessRunner.run(
                executable: "/usr/bin/pkgbuild",
                arguments: [
                    "--root", payload.path,
                    "--identifier", "com.example.hammer-control.test",
                    "--version", version,
                    pkg.path,
                ],
                timeout: 120
            )

            guard case .success = result else {
                throw XCTSkip("pkgbuild is not available on this machine.")
            }

            return pkg
        }

        func productArchive(component: URL) async throws -> URL {
            let product = root.appendingPathComponent("product.pkg")

            let result = await ProcessRunner.run(
                executable: "/usr/bin/productbuild",
                arguments: ["--package", component.path, product.path],
                timeout: 120
            )

            guard case .success = result else {
                throw XCTSkip("productbuild is not available on this machine.")
            }

            return product
        }
    }
    #endif
}
