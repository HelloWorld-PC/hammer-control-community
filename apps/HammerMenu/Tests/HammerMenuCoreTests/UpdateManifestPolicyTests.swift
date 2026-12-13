import XCTest
@testable import HammerMenuCore

final class UpdateManifestPolicyTests: XCTestCase {
    func test_versions_are_strict() {
        XCTAssertTrue(UpdateManifestPolicy.validVersion("0.2.5"))
        XCTAssertTrue(UpdateManifestPolicy.validVersion("1.2.3.4"))
        XCTAssertFalse(UpdateManifestPolicy.validVersion("0.3.0-PU4229499S"))
        XCTAssertFalse(UpdateManifestPolicy.validVersion("../../evil"))
        XCTAssertFalse(UpdateManifestPolicy.validVersion("0"))
    }

    func test_checksums_are_exactly_64_hex_characters() {
        XCTAssertTrue(UpdateManifestPolicy.validSHA256(String(repeating: "a", count: 64)))
        XCTAssertFalse(UpdateManifestPolicy.validSHA256(String(repeating: "a", count: 63)))
        XCTAssertFalse(UpdateManifestPolicy.validSHA256(String(repeating: "z", count: 64)))
    }

    func test_package_hosts_are_limited() {
        XCTAssertTrue(
            UpdateManifestPolicy.allowedPackageURL(
                "https://github.com/HelloWorld-PC/patch-engine/releases/download/v0.2.5/HammerControl.pkg"
            )
        )
        XCTAssertTrue(
            UpdateManifestPolicy.allowedPackageURL(
                "https://objects.githubusercontent.com/asset.pkg"
            )
        )
        XCTAssertFalse(
            UpdateManifestPolicy.allowedPackageURL("https://evil.example/HammerControl.pkg")
        )
        XCTAssertFalse(
            UpdateManifestPolicy.allowedPackageURL("http://github.com/HammerControl.pkg")
        )
    }

    func test_the_team_id_is_parsed_from_the_signer_line() {
        let output = """
        Package "HammerControl-0.3.0-PU4229499S.pkg":
           Status: signed by a developer certificate issued by Apple for distribution
           Certificate Chain:
            1. Developer ID Installer: HelloWorld P.C. (PU4229499S)
        """

        XCTAssertEqual(UpdateManifestPolicy.teamID(fromPkgutilOutput: output), "PU4229499S")
        XCTAssertNil(
            UpdateManifestPolicy.teamID(
                fromPkgutilOutput: "Package \"HammerControl-0.3.0-PU4229499S.pkg\":"
            )
        )
    }

    func test_the_edition_must_match_when_present() {
        XCTAssertTrue(UpdateManifestPolicy.editionMatches(nil, expected: "community"))
        XCTAssertTrue(UpdateManifestPolicy.editionMatches("Community", expected: "community"))
        XCTAssertFalse(UpdateManifestPolicy.editionMatches("enterprise", expected: "community"))
    }
}
