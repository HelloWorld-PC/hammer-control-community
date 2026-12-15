import Foundation

/// The local pq-doctor report written by `pq-report`.
public struct PqReport: Codable, Sendable {
    public let tool: String
    public let version: String?
    public let schemaVersion: String
    public let machineId: String?
    public let hostname: String?
    public let asset: String?
    public let os: String?
    public let generatedAtUnix: Int?
    public let scope: String?
    public let profile: String?
    public let counts: PqCounts?
    public let coverage: PqCoverage?
    public let findings: [PqFinding]

    enum CodingKeys: String, CodingKey {
        case tool, version, hostname, asset, os, scope, profile, counts, coverage, findings
        case schemaVersion = "schema_version"
        case machineId = "machine_id"
        case generatedAtUnix = "generated_at_unix"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        tool = try container.decodeIfPresent(String.self, forKey: .tool) ?? "pq-doctor"
        version = try container.decodeIfPresent(String.self, forKey: .version)
        schemaVersion = try container.decodeIfPresent(String.self, forKey: .schemaVersion) ?? "1.1"
        machineId = try container.decodeIfPresent(String.self, forKey: .machineId)
        hostname = try container.decodeIfPresent(String.self, forKey: .hostname)
        asset = try container.decodeIfPresent(String.self, forKey: .asset)
        os = try container.decodeIfPresent(String.self, forKey: .os)
        generatedAtUnix = try container.decodeIfPresent(Int.self, forKey: .generatedAtUnix)
        scope = try container.decodeIfPresent(String.self, forKey: .scope)
        profile = try container.decodeIfPresent(String.self, forKey: .profile)
        counts = try container.decodeIfPresent(PqCounts.self, forKey: .counts)
        coverage = try container.decodeIfPresent(PqCoverage.self, forKey: .coverage)
        findings = try container.decodeIfPresent([PqFinding].self, forKey: .findings) ?? []
    }

    public var readiness: String {
        if let counts {
            if counts.notPq > 0 {
                return "not_ready"
            }

            if counts.partial > 0 {
                return "partial"
            }

            if counts.pq > 0 {
                return "ready"
            }
        }

        return "unknown"
    }

    public var coveragePercent: Int? {
        coverage?.percent
    }
}

public struct PqCounts: Codable, Sendable {
    public let pq: Int
    public let partial: Int
    public let notPq: Int
    public let unknown: Int
    public let info: Int
    public let total: Int

    enum CodingKeys: String, CodingKey {
        case pq, partial, unknown, info, total
        case notPq = "not_pq"
    }
}

public struct PqCoverage: Codable, Sendable {
    public let pq: Int
    public let partial: Int
    public let notPq: Int
    public let unknown: Int
    public let total: Int
    public let percent: Int

    enum CodingKeys: String, CodingKey {
        case pq, partial, unknown, total, percent
        case notPq = "not_pq"
    }
}

public struct PqFinding: Codable, Sendable, Identifiable {
    public let id: String
    public let layer: String?
    public let section: String?
    public let status: String
    public let detail: String?
    public let check: String?
    public let fix: PqFix?
    public let evidence: PqEvidence?
    public let connections: [PqConnection]?

    public var severity: String {
        switch status.lowercased() {
        case "not_pq":
            return "high"
        case "partial":
            return "medium"
        case "unknown":
            return "low"
        default:
            return "info"
        }
    }

    public var statusLabel: String {
        switch status.lowercased() {
        case "pq":
            return "PQ"
        case "not_pq":
            return "Classical"
        case "partial":
            return "Partial"
        case "info":
            return "Info"
        default:
            return status.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}

public struct PqFix: Codable, Sendable {
    public let summary: String?
    public let steps: [PqFixStep]?
    public let verify: String?
}

public struct PqFixStep: Codable, Sendable, Identifiable {
    public var id: String { text + (code ?? "") }
    public let text: String
    public let code: String?
}

public struct PqEvidence: Codable, Sendable {
    public let protocolName: String?
    public let endpoint: String?
    public let version: String?
    public let keyExchange: String?
    public let signature: String?
    public let cert: PqCertificate?

    enum CodingKeys: String, CodingKey {
        case endpoint, version, signature, cert
        case protocolName = "protocol"
        case keyExchange = "key_exchange"
    }
}

public struct PqCertificate: Codable, Sendable {
    public let subject: String?
    public let issuer: String?
    public let keyAlgorithm: String?
    public let keySize: Int?
    public let curve: String?
    public let signatureAlgorithm: String?
    public let notBeforeUnix: Int?
    public let notAfterUnix: Int?
    public let sha256: String?
    public let pq: Bool?

    enum CodingKeys: String, CodingKey {
        case subject, issuer, curve, sha256, pq
        case keyAlgorithm = "key_algorithm"
        case keySize = "key_size"
        case signatureAlgorithm = "signature_algorithm"
        case notBeforeUnix = "not_before_unix"
        case notAfterUnix = "not_after_unix"
    }
}

public struct PqConnection: Codable, Sendable, Identifiable {
    public var id: String {
        [proto, client, server, serverName].compactMap { $0 }.joined(separator: "|")
    }

    public let proto: String?
    public let client: String?
    public let server: String?
    public let serverName: String?
    public let status: String?
    public let chosen: String?
    public let version: String?
    public let process: String?

    enum CodingKeys: String, CodingKey {
        case proto, client, server, status, chosen, version, process
        case serverName = "server_name"
    }
}
