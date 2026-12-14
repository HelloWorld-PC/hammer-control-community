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
    /// Public half of the enterprise ML-DSA-65 signing key. The private key is
    /// held outside the repository and used only by the license issuer.
    public static let productionPublicKeyHex = "9147507842b3b9135207cf2ef226063850b198213f0a974d1c1d99ea9c889823816c004eb02b37d4b8e0ea43c86682d9633aeae3160fd5c5390e9254293e324cd014872d02a04644aff00d39c4f7f987c84204ccff193dbf37d0e5ba089f886ca1f2dcf925a1dac7522fba3fb1b79876693e452cc0410c82f6fc73905e783071ce98c40e498149043c6ffee8d41803ac8bf42ed107358eece834ddd0e05a9222ab7ecf2939745f1ea42743cd69972df5f78cb806094f4c4e28415a9300691b5cb53c8d1e4046d4da1af32e66ee01223528b36f86230e0352834c701d7a3689662ec661901cfe084bdba2e89d00025f83f6ed2d8c982eb777cc1c07c51db4a6f10284d6ffc2f0294909ff2eacd933acb7ce48581f7809b44b5ed255df06879181cfd6a858b20b2e4c7c72ad593482cf1aed1f8bd08d4f9b694bbd46e7a0b36f9b41bf066d924987f22ff1a2550807a81091aa1241ced69b245d2dfd294e268bf822c8f8af13eb528e606443a2430ec79ed02578d6f99f3bec620d6f562a7df89ad6d6093c290a6603158e6dfea6e14bf711dab786d13b8d23466fdad1e70844f9c99530e5aa4b4ca486674c71ac77573beb04c737b845498f01d01a5ecf0235d1c770f25e70afaa3d0abe8cd9220ab4163fc73711726ebf675a2046dfe928e36e1e389d3ba9f5e22931ffd2a7145d14368ddd505e1683ca49cf55c0d78c323c3f77e87bd3cd1b2a51320fde3def0a63c1d9cc9b729fb0b321b94b25ad8bed285d9ca4dbe5520f28718ac85e2bed94a338077a62efaf5cdbb9b0d52d72aa70d5b7f9ea0dfb0c4af2b7fcd4ddf9bb7c3d9e4d989249e73e8a8cbbbc4b3f7d898c1d449993d44bf8fdadc1096637739511da54f2fbb0f10e861cfe7db9bca464541ddfcb562a3cc523b0eb2ab1492bca09a898255bfced087776aebfce1b987aa21a9eef2b9440071d20ba654d28f2885c6e13438c4d7b26e41355d0d51e0bdb1c277eca804ab7f2a28dca2bb0757cdc1e7e4ef45dae62bb2e012bd52fd3b84aa81747caa08ec3dde0ed2716c40653bd2fd6784870890b58b78b30736d83af14037c00e19a3e883d20849fab4a19291b352869130ced03e5e136a37fb20f91406977db8f56b189a9fb421506bafbd721fc96756653d4127d4644a50b8e30eeb1518b176a2c9f8b399e608c2d5f596cf491c9eda3ca0d26b6f6e1ab54e274107f49f3c8fa5056632b7a5b17fb85d34efdd28a1b22fe16264594ac3a095fc4fbf94d1f31e8d7c4612054108bd1e4423c5de13d9fcab83d285cd044351643ae3af501661f0781a68f0b7ec844217e555cd4f65b5e02fa360ac11e1a416089b43d90c6fb3ea3ee6022e50a95c2e9c15eb653b482d4288938bcfbe3edd975b0c6f06ff51043bfdc0bfd8ab5361ea6e44052215cd5ac739487c69e04592ff7e40a6fad0a1574f134c676424c7b11cc69991b17b4b48e2ae391428d59a5997771dba4ad8d38c710864302e0ecd4fae77c881a3aacd6766d3ffb52b4acfaa8421f6dbebd4e80999a534884faa09418920b7f524f6d9a5fe6020522e40f9ae92f66ea9b3750af6a066e162a919ee6d6fb3c346808d067617634b199911413836e2312a01c14b1c2b3241e90556681cb72456e88f3a549278dd9a3b01eb0b90fcadae859a7057e7c8b224c8609815da13b80a44cd07c2bc66a107087bf2fd66f29147bc46f8cfee827d67b6e25fcd22ba675e3985e3a519a8dd21103fa085aa9d86a56515a2b2eae98f3db1457224de545ea90bbe702356520abc9b7d02e3f93207fa126f2991f830b01c33d959df3b1de9eb9ed9993ea01bd39f1d816c0fcc51ed39fbc761254e6523a8b8e3fa24a3b9031f846ece25cca96295e678019a00f420a6723797c55509f66a39bece4b9a68a06ab9f410cc8f9ba11d80857b53401955f9923c0b1ff8219be8c8f80f08bb86b0563ea4b579a0d2c84684fd6cae88b62729f029e5e92ba5b7d61c58b0690b97ae9ad61e3e7694254dc1a929fcdb23db901129233b4e2dd611ccea5fef686e31801e4fc6832f4ef060166c4f02f7cd2dcfb2337c48eed7d2fb9920c1cbe5f5666739c781d7b2f2d31ae94028922ffe10346aaf33bf94a59f03a15238968075ae8773f202176e3310853ba69f03bd8a4d10593c49807fb5c6bab338bfc2b5648676788a05cfc6e824b370f96d33d3b41e8fedd5db863276052a606f7c8e6c42847c1c08af83cf81a9221da8356f16411941bdefd6daff113542fb9e18e94816a38264d8278f0d95bfc725931cd92226c392a03cf3e7ba62a4fa6d4df8c92a51ade65bb87f8dc3f65e58156d4cfed01fc49e59265f7f9762c2d4334075fbf35b94184fee52fceaf8cb6845125899667291a59e89d8f46c663d0330455614e1087b5fca5d86c10aa04f2147ba7b14c3258315b7c40fe160de234b44c1020a37a9f88b8601f41f133f21338eb3c8906e0f0ee634f31c0261e6d90168c7dccbf4a36f0ecf8f8f8151daf77b420a7b9c6ee4a5e21da845933163c669a6b78e0fbcdbcd70e4fc8731cb38c5e05f5104775ec4c59317296ac16d8968d044c347498f07aac6f79a07355ec7b4e8ac81d043597139c5aeb3306b96d27c7cd6ea6f63214b18a995f68d1b2d14a64f39bb09aa65c16b365478150d7562e531f809bb77103c2085126d0afdb59fbcb3eb5bb49ec09caa2ccf5b812450dc57ee51daaa602d37026016b774b781818e3aa9612dace98ef7a37789c7275b9"
    /// Ed25519 key used only while a Mac still carries a license issued before
    /// the ML-DSA-65 cutover. Remove once the fleet is on ML-DSA licenses.
    public static let legacyEdPublicKeyBase64 = "xtL5GvHvpxolRbHqEdi3FrlKJqtKRElNoWhF4g96f9w="
    public static let payloadVersion = "v1"

    public typealias SignatureCheck = (_ payload: Data, _ signature: Data) -> Bool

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
        publicKeyHex: String = productionPublicKeyHex,
        legacyEdPublicKeyBase64: String = legacyEdPublicKeyBase64,
        now: Date = Date(),
        signatureCheck: SignatureCheck? = nil
    ) throws -> EnterpriseLicense {
        guard let signature = Data(base64Encoded: license.signature) else {
            throw LicenseError.malformed
        }

        let payload = Data(payload(for: license).utf8)
        let valid = signatureCheck?(payload, signature)
            ?? verifies(
                payload: payload,
                signature: signature,
                signatureBase64: license.signature,
                publicKeyHex: publicKeyHex,
                legacyEdPublicKeyBase64: legacyEdPublicKeyBase64
            )

        guard valid else {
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

    /// ML-DSA-65 verification lives in the bundled engine, so it works on
    /// macOS 13 where CryptoKit has no FIPS 204 support. A 64-byte signature is
    /// a legacy Ed25519 license and is accepted only during the cutover.
    private static func verifies(
        payload: Data,
        signature: Data,
        signatureBase64: String,
        publicKeyHex: String,
        legacyEdPublicKeyBase64: String
    ) -> Bool {
        switch signature.count {
        case 3309:
            return engineVerifies(
                payload: payload,
                signature: signatureBase64,
                publicKeyHex: publicKeyHex
            )
        case 64:
            guard
                let keyData = Data(base64Encoded: legacyEdPublicKeyBase64),
                let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData)
            else {
                return false
            }

            return key.isValidSignature(signature, for: payload)
        default:
            return false
        }
    }

    private static func engineVerifies(
        payload: Data,
        signature: String,
        publicKeyHex: String
    ) -> Bool {
        let path = Config.patchEngineBinary

        guard FileManager.default.isExecutableFile(atPath: path) else {
            return false
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = [
            "license-verify",
            "--payload", String(decoding: payload, as: UTF8.self),
            "--signature", signature,
            "--key", publicKeyHex,
        ]
        process.standardOutput = Pipe()
        process.standardError = Pipe()

        do {
            try process.run()
        } catch {
            return false
        }

        process.waitUntilExit()

        return process.terminationStatus == 0
    }
}

public enum LicenseStore {
    public static let managedProfilePath =
        "/Library/Managed Preferences/com.helloworldpc.hammer-control.enterprise.plist"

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
