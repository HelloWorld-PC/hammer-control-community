import CryptoKit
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
                "https://github.com/HelloWorld-PC/hammer-control-community/releases/download/v0.2.5/HammerControl.pkg"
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

    func test_the_manifest_signature_is_verified() throws {
        let key = Curve25519.Signing.PrivateKey()
        let data = Data("{\"version\":\"0.3.0\"}".utf8)
        let signature = try key.signature(for: data)
        let hex = signature.map { String(format: "%02x", $0) }.joined()
        let publicKey = key.publicKey.rawRepresentation.base64EncodedString()

        XCTAssertTrue(
            UpdateManifestPolicy.verifyManifest(
                data,
                signatureHex: hex,
                publicKeyBase64: publicKey
            )
        )
        XCTAssertFalse(
            UpdateManifestPolicy.verifyManifest(
                Data("{\"version\":\"9.9.9\"}".utf8),
                signatureHex: hex,
                publicKeyBase64: publicKey
            )
        )
        XCTAssertFalse(
            UpdateManifestPolicy.verifyManifest(
                data,
                signatureHex: "zz",
                publicKeyBase64: publicKey
            )
        )
    }

    func test_the_package_version_comes_from_package_info() {
        let xml = #"<?xml version="1.0" encoding="utf-8"?><pkg-info overwrite-permissions="true" relocatable="false" identifier="com.helloworldpc.hammer-control" version="0.2.5" format-version="2">"#
        XCTAssertEqual(UpdateManifestPolicy.packageVersion(fromPackageInfo: xml), "0.2.5")
        XCTAssertNil(
            UpdateManifestPolicy.packageVersion(
                fromPackageInfo: #"<pkg-info version="0.2.5-PU4229499S">"#
            )
        )
        XCTAssertNil(UpdateManifestPolicy.packageVersion(fromPackageInfo: "<pkg-info>"))
    }

    func test_the_package_version_comes_from_a_product_archive() {
        let xml = #"<pkg-ref id="com.helloworldpc.hammer-control.enterprise" version="0.4.3" onConclusion="none">#HammerControl-Enterprise-0.4.3.pkg</pkg-ref>"#

        XCTAssertEqual(UpdateManifestPolicy.packageVersion(fromDistribution: xml), "0.4.3")
        XCTAssertNil(
            UpdateManifestPolicy.packageVersion(
                fromDistribution: #"<pkg-ref version="0.4.3-PU4229499S">"#
            )
        )
        XCTAssertNil(UpdateManifestPolicy.packageVersion(fromDistribution: "<pkg-ref>"))
    }

    func test_the_edition_must_match_when_present() {
        XCTAssertTrue(UpdateManifestPolicy.editionMatches(nil, expected: "community"))
        XCTAssertTrue(UpdateManifestPolicy.editionMatches("Community", expected: "community"))
        XCTAssertFalse(UpdateManifestPolicy.editionMatches("enterprise", expected: "community"))
    }

    func test_a_newer_package_is_accepted_when_the_header_lags() {
        XCTAssertTrue(
            UpdateManifestPolicy.acceptsDownloadedVersion(
                "0.4.5",
                expected: "0.4.5",
                current: "0.4.4"
            )
        )
        XCTAssertTrue(
            UpdateManifestPolicy.acceptsDownloadedVersion(
                "0.4.5",
                expected: "0.4.4",
                current: "0.4.4"
            )
        )
        XCTAssertTrue(
            UpdateManifestPolicy.acceptsDownloadedVersion(
                "0.4.4",
                expected: nil,
                current: "0.4.4"
            )
        )
        XCTAssertFalse(
            UpdateManifestPolicy.acceptsDownloadedVersion(
                "0.4.4",
                expected: "0.4.5",
                current: "0.4.4"
            )
        )
    }
}
