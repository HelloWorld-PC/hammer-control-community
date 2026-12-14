import CryptoKit
import Foundation
import XCTest

@testable import HammerMenuCore

final class EnterpriseLicenseTests: XCTestCase {
    private let accepts: LicenseVerifier.SignatureCheck = { _, _ in true }
    private let rejects: LicenseVerifier.SignatureCheck = { _, _ in false }

    private func signed(
        organization: String = "Acme",
        plan: String = "enterprise",
        features: [String] = Capabilities.enterpriseFeatureKeys,
        issuedAt: String = "2026-01-01T00:00:00Z",
        expiresAt: String = "2099-01-01T00:00:00Z",
        signature: String = Data([0xAA, 0xBB]).base64EncodedString()
    ) -> EnterpriseLicense {
        EnterpriseLicense(
            organization: organization,
            plan: plan,
            features: features,
            issuedAt: issuedAt,
            expiresAt: expiresAt,
            signature: signature
        )
    }

    func testAValidLicenseVerifies() throws {
        XCTAssertNoThrow(
            try LicenseVerifier.verify(signed(), signatureCheck: accepts)
        )
    }

    func testAFutureDatedLicenseIsRejected() throws {
        XCTAssertThrowsError(
            try LicenseVerifier.verify(
                signed(issuedAt: "2099-01-01T00:00:00Z"),
                signatureCheck: accepts
            )
        ) { error in
            XCTAssertEqual(error as? LicenseError, .notYetValid)
        }
    }

    func testAnUnsupportedFeatureIsRejected() throws {
        XCTAssertThrowsError(
            try LicenseVerifier.verify(
                signed(features: ["root_everything"]),
                signatureCheck: accepts
            )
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
        let license = signed()
        let tampered = EnterpriseLicense(
            organization: "Other",
            plan: license.plan,
            features: license.features,
            issuedAt: license.issuedAt,
            expiresAt: license.expiresAt,
            signature: license.signature
        )

        XCTAssertThrowsError(
            try LicenseVerifier.verify(tampered, signatureCheck: rejects)
        ) { error in
            XCTAssertEqual(error as? LicenseError, .invalidSignature)
        }
    }

    func testAMalformedSignatureIsRejected() throws {
        XCTAssertThrowsError(
            try LicenseVerifier.verify(signed(signature: "not-base64!!"), signatureCheck: accepts)
        ) { error in
            XCTAssertEqual(error as? LicenseError, .malformed)
        }
    }

    func testAnExpiredLicenseIsRejected() throws {
        XCTAssertThrowsError(
            try LicenseVerifier.verify(
                signed(expiresAt: "2020-01-01T00:00:00Z"),
                signatureCheck: accepts
            )
        ) { error in
            XCTAssertEqual(error as? LicenseError, .expired)
        }
    }

    func testANonEnterprisePlanIsRejected() throws {
        XCTAssertThrowsError(
            try LicenseVerifier.verify(signed(plan: "pilot"), signatureCheck: accepts)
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

    func testALegacyEd25519LicenseVerifiesDuringTheCutover() throws {
        let key = Curve25519.Signing.PrivateKey()
        let unsigned = signed()
        let payload = Data(LicenseVerifier.payload(for: unsigned).utf8)
        let signature = try key.signature(for: payload)
        let license = EnterpriseLicense(
            organization: unsigned.organization,
            plan: unsigned.plan,
            features: unsigned.features,
            issuedAt: unsigned.issuedAt,
            expiresAt: unsigned.expiresAt,
            signature: signature.base64EncodedString()
        )

        XCTAssertNoThrow(
            try LicenseVerifier.verify(
                license,
                legacyEdPublicKeyBase64: key.publicKey.rawRepresentation.base64EncodedString()
            )
        )
    }
}
