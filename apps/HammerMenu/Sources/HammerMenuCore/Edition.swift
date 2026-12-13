import Foundation

public enum Edition: String, Sendable {
    case community
    case enterprise
}

public struct Capabilities: Equatable, Sendable {
    public let controlPlane: Bool
    public let fleetReporting: Bool
    public let evidence: Bool
    public let integrations: Bool
    public let identity: Bool
    public let audit: Bool
    public let enterpriseModules: Bool
    public let selfUpdate: Bool

    public static let community = Capabilities(
        controlPlane: false,
        fleetReporting: false,
        evidence: false,
        integrations: false,
        identity: false,
        audit: false,
        enterpriseModules: false,
        selfUpdate: true
    )

    public static let enterprise = Capabilities(
        controlPlane: true,
        fleetReporting: true,
        evidence: true,
        integrations: true,
        identity: true,
        audit: true,
        enterpriseModules: true,
        selfUpdate: false
    )

    public static let locked = Capabilities(
        controlPlane: false,
        fleetReporting: false,
        evidence: false,
        integrations: false,
        identity: false,
        audit: false,
        enterpriseModules: false,
        selfUpdate: false
    )

    public static func from(features: [String]) -> Capabilities? {
        let unique = Set(features)
        let known = Set(enterpriseFeatureKeys)

        guard !unique.isEmpty, unique.count == features.count, unique.isSubset(of: known) else {
            return nil
        }

        return Capabilities(
            controlPlane: unique.contains("control_plane"),
            fleetReporting: unique.contains("fleet_reporting"),
            evidence: unique.contains("evidence"),
            integrations: unique.contains("integrations"),
            identity: unique.contains("identity"),
            audit: unique.contains("audit"),
            enterpriseModules: unique.contains("enterprise_modules"),
            selfUpdate: false
        )
    }

    public static let enterpriseFeatureKeys = [
        "control_plane",
        "fleet_reporting",
        "evidence",
        "integrations",
        "identity",
        "audit",
        "enterprise_modules",
    ]
}

public enum LicenseState: Equatable, Sendable {
    case community
    case licensed(EnterpriseLicense)
    case missing
    case invalid(String)
}

public enum EditionResolver {
    /// The edition compiled into this build. Community builds cannot enable
    /// enterprise capabilities even if a license file is present.
    public static var compiledEdition: Edition {
        #if ENTERPRISE
            return .enterprise
        #else
            return .community
        #endif
    }

    public static func resolve(
        now: Date = Date()
    ) -> (edition: Edition, capabilities: Capabilities, state: LicenseState) {
        guard compiledEdition == .enterprise else {
            return (.community, .community, .community)
        }

        guard let license = LicenseStore.load() else {
            return (.enterprise, .locked, .missing)
        }

        do {
            let verified = try LicenseVerifier.verify(license, now: now)
            guard let capabilities = Capabilities.from(features: verified.features) else {
                return (.enterprise, .locked, .invalid("The license grants no usable features."))
            }

            return (.enterprise, capabilities, .licensed(verified))
        } catch {
            return (.enterprise, .locked, .invalid(error.localizedDescription))
        }
    }
}
