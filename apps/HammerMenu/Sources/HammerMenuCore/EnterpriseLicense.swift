import CryptoKit
import Foundation

/// A signed enterprise entitlement.
///
/// The payload is a deterministic pipe-separated string so the signature does
/// not depend on JSON key ordering:
///
///     v1|organization|plan|feature,feature|issued_at|expires_at
public struct EnterpriseLicense: Codable, Equatable, Sendable {
    public let organization: String
    public let plan: String
    public let features: [String]
    public let issuedAt: String
    public let expiresAt: String
    public let signature: String

    enum CodingKeys: String, CodingKey {
        case organization
        case plan
        case features
        case issuedAt = "issued_at"
        case expiresAt = "expires_at"
        case signature
    }

    public init(
        organization: String,
        plan: String,
        features: [String],
        issuedAt: String,
        expiresAt: String,
        signature: String
    ) {
        self.organization = organization
        self.plan = plan
        self.features = features
        self.issuedAt = issuedAt
        self.expiresAt = expiresAt
        self.signature = signature
    }

    public static let preview = EnterpriseLicense(
        organization: "Preview",
        plan: "enterprise",
        features: Capabilities.enterpriseFeatureKeys,
        issuedAt: "2026-01-01T00:00:00Z",
        expiresAt: "2099-01-01T00:00:00Z",
        signature: ""
    )
}

public enum LicenseError: Error, Equatable, LocalizedError {
    case malformed
    case invalidSignature
    case notYetValid
    case unsupportedFeature
    case expired
    case invalidPlan

    public var errorDescription: String? {
        switch self {
        case .malformed:
            return "The enterprise license is not valid JSON or is missing fields."
        case .invalidSignature:
            return "The enterprise license signature does not match."
        case .notYetValid:
            return "The enterprise license is not valid yet."
        case .unsupportedFeature:
            return "The enterprise license grants no supported features."
        case .expired:
            return "The enterprise license has expired."
        case .invalidPlan:
            return "The enterprise license is not for a Fleet or Enterprise plan."
        }
    }
}

public enum LicenseVerifier {
    /// Public half of the enterprise signing key. The private key is held
    /// outside the repository and used only by the license issuer.
    public static let productionPublicKey = "xtL5GvHvpxolRbHqEdi3FrlKJqtKRElNoWhF4g96f9w="
    public static let payloadVersion = "v1"

    public static func payload(for license: EnterpriseLicense) -> String {
        [
            payloadVersion,
            license.organization,
            license.plan,
            license.features.joined(separator: ","),
            license.issuedAt,
            license.expiresAt,
        ].joined(separator: "|")
    }

    public static func verify(
        _ license: EnterpriseLicense,
        publicKeyBase64: String = productionPublicKey,
        now: Date = Date()
    ) throws -> EnterpriseLicense {
        guard
            let signature = Data(base64Encoded: license.signature),
            let keyData = Data(base64Encoded: publicKeyBase64),
            let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData)
        else {
            throw LicenseError.malformed
        }

        guard key.isValidSignature(signature, for: Data(payload(for: license).utf8)) else {
            throw LicenseError.invalidSignature
        }

        guard license.plan == "fleet" || license.plan == "enterprise" else {
            throw LicenseError.invalidPlan
        }

        let formatter = ISO8601DateFormatter()

        guard let issued = formatter.date(from: license.issuedAt) else {
            throw LicenseError.malformed
        }

        // A little skew is fine, a future-dated license is not.
        guard issued <= now.addingTimeInterval(300) else {
            throw LicenseError.notYetValid
        }

        guard let expires = formatter.date(from: license.expiresAt), expires > now, expires > issued else {
            throw LicenseError.expired
        }

        guard Capabilities.from(features: license.features) != nil else {
            throw LicenseError.unsupportedFeature
        }

        return license
    }
}

public enum LicenseStore {
    public static let managedProfilePath =
        "/Library/Managed Preferences/com.helloworldpc.patch-engine.plist"

    public static var localPath: String {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("hammer-control", isDirectory: true)
            .appendingPathComponent("enterprise.license")

        return support?.path ?? ""
    }

    public static func load() -> EnterpriseLicense? {
        loadFromManagedProfile() ?? loadFromFile(localPath)
    }

    public static func loadFromManagedProfile() -> EnterpriseLicense? {
        guard
            let profile = NSDictionary(contentsOfFile: managedProfilePath) as? [String: Any],
            let raw = profile["enterprise_license"] as? String,
            let data = raw.data(using: .utf8)
        else {
            return nil
        }

        return try? JSONDecoder().decode(EnterpriseLicense.self, from: data)
    }

    public static func loadFromFile(_ path: String) -> EnterpriseLicense? {
        guard !path.isEmpty, let data = FileManager.default.contents(atPath: path) else {
            return nil
        }

        return try? JSONDecoder().decode(EnterpriseLicense.self, from: data)
    }
}
