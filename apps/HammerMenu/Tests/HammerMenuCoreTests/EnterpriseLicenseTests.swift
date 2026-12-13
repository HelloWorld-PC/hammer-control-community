import CryptoKit
import Foundation
import XCTest

@testable import HammerMenuCore

final class EnterpriseLicenseTests: XCTestCase {
    private func signed(
        key: Curve25519.Signing.PrivateKey,
        organization: String = "Acme",
        plan: String = "enterprise",
        features: [String] = Capabilities.enterpriseFeatureKeys,
        issuedAt: String = "2026-01-01T00:00:00Z",
        expiresAt: String = "2099-01-01T00:00:00Z"
    ) throws -> EnterpriseLicense {
        let unsigned = EnterpriseLicense(
            organization: organization,
            plan: plan,
            features: features,
            issuedAt: issuedAt,
            expiresAt: expiresAt,
            signature: ""
        )
        let payload = LicenseVerifier.payload(for: unsigned)
        let signature = try key.signature(for: Data(payload.utf8))

        return EnterpriseLicense(
            organization: organization,
            plan: plan,
            features: unsigned.features,
            issuedAt: unsigned.issuedAt,
            expiresAt: unsigned.expiresAt,
            signature: signature.base64EncodedString()
        )
    }

    func testAValidLicenseVerifies() throws {
        let key = Curve25519.Signing.PrivateKey()
        let license = try signed(key: key)
        let publicKey = key.publicKey.rawRepresentation.base64EncodedString()

        XCTAssertNoThrow(
            try LicenseVerifier.verify(license, publicKeyBase64: publicKey)
        )
    }

    func testAFutureDatedLicenseIsRejected() throws {
        let key = Curve25519.Signing.PrivateKey()
        let license = try signed(key: key, issuedAt: "2099-01-01T00:00:00Z")
        let publicKey = key.publicKey.rawRepresentation.base64EncodedString()

        XCTAssertThrowsError(
            try LicenseVerifier.verify(license, publicKeyBase64: publicKey)
        ) { error in
            XCTAssertEqual(error as? LicenseError, .notYetValid)
        }
    }

    func testAnUnsupportedFeatureIsRejected() throws {
        let key = Curve25519.Signing.PrivateKey()
        let license = try signed(key: key, features: ["root_everything"])
        let publicKey = key.publicKey.rawRepresentation.base64EncodedString()

        XCTAssertThrowsError(
            try LicenseVerifier.verify(license, publicKeyBase64: publicKey)
        ) { error in
            XCTAssertEqual(error as? LicenseError, .unsupportedFeature)
        }
    }

    func testAFleetLicenseDoesNotGrantEnterpriseModules() throws {
        let capabilities = Capabilities.from(features: [
            "control_plane",
            "fleet_reporting",
            "evidence",
        ])

        XCTAssertEqual(capabilities?.fleetReporting, true)
        XCTAssertEqual(capabilities?.evidence, true)
        XCTAssertEqual(capabilities?.enterpriseModules, false)
        XCTAssertEqual(capabilities?.selfUpdate, false)
    }

    func testUnknownAndDuplicateFeaturesAreRejected() {
        XCTAssertNil(Capabilities.from(features: []))
        XCTAssertNil(Capabilities.from(features: ["control_plane", "control_plane"]))
        XCTAssertNil(Capabilities.from(features: ["control_plane", "unknown"]))
    }

    func testAnInvalidSignatureIsRejected() throws {
        let key = Curve25519.Signing.PrivateKey()
        let license = try signed(key: key)
        let publicKey = key.publicKey.rawRepresentation.base64EncodedString()
        let tampered = EnterpriseLicense(
            organization: "Other",
            plan: license.plan,
            features: license.features,
            issuedAt: license.issuedAt,
            expiresAt: license.expiresAt,
            signature: license.signature
        )

        XCTAssertThrowsError(
            try LicenseVerifier.verify(tampered, publicKeyBase64: publicKey)
        ) { error in
            XCTAssertEqual(error as? LicenseError, .invalidSignature)
        }
    }

    func testAnExpiredLicenseIsRejected() throws {
        let key = Curve25519.Signing.PrivateKey()
        let license = try signed(key: key, expiresAt: "2020-01-01T00:00:00Z")
        let publicKey = key.publicKey.rawRepresentation.base64EncodedString()

        XCTAssertThrowsError(
            try LicenseVerifier.verify(license, publicKeyBase64: publicKey)
        ) { error in
            XCTAssertEqual(error as? LicenseError, .expired)
        }
    }

    func testANonEnterprisePlanIsRejected() throws {
        let key = Curve25519.Signing.PrivateKey()
        let license = try signed(key: key, plan: "pilot")
        let publicKey = key.publicKey.rawRepresentation.base64EncodedString()

        XCTAssertThrowsError(
            try LicenseVerifier.verify(license, publicKeyBase64: publicKey)
        ) { error in
            XCTAssertEqual(error as? LicenseError, .invalidPlan)
        }
    }

    func testCommunityCapabilitiesAreLocalOnly() {
        XCTAssertFalse(Capabilities.community.controlPlane)
        XCTAssertFalse(Capabilities.community.fleetReporting)
        XCTAssertFalse(Capabilities.community.enterpriseModules)
        XCTAssertTrue(Capabilities.community.selfUpdate)
    }

    func testEnterpriseCapabilitiesAreFull() {
        XCTAssertTrue(Capabilities.enterprise.controlPlane)
        XCTAssertTrue(Capabilities.enterprise.fleetReporting)
        XCTAssertTrue(Capabilities.enterprise.enterpriseModules)
        XCTAssertFalse(Capabilities.enterprise.selfUpdate)
    }
}
