import Foundation
import HammerMenuCore

/// The environment a self-serve Mac is bound to.
struct Enrollment: Codable, Sendable {
    struct Organization: Codable, Sendable {
        let name: String
        let publicId: String

        enum CodingKeys: String, CodingKey {
            case name
            case publicId = "public_id"
        }
    }

    struct User: Codable, Sendable {
        let name: String
        let publicId: String

        enum CodingKeys: String, CodingKey {
            case name
            case publicId = "public_id"
        }
    }

    struct Environment: Codable, Sendable {
        let name: String
        let publicId: String
        let kind: String

        enum CodingKeys: String, CodingKey {
            case name
            case publicId = "public_id"
            case kind
        }
    }

    let organization: Organization
    let user: User?
    let environment: Environment
    let controlPlaneURL: String
    let dashboardURL: String
    let ingestToken: String
    let catalogURL: String?
    /// ML-DSA-65 key for the environment catalog, from the enrollment claim.
    let catalogPQPublicKey: String?
    /// How often the agent checks the catalog for app updates.
    let checkIntervalHours: Int
    /// How often the agent sends a status report to the control plane.
    let reportIntervalMinutes: Int?
    /// How often the agent sends a post-quantum report to the control plane.
    let pqReportIntervalMinutes: Int?
    let enrolledAt: String

    enum CodingKeys: String, CodingKey {
        case organization
        case user
        case environment
        case controlPlaneURL = "control_plane_url"
        case dashboardURL = "dashboard_url"
        case ingestToken = "ingest_token"
        case catalogURL = "catalog_url"
        case catalogPQPublicKey = "catalog_pq_public_key"
        case checkIntervalHours = "report_interval_hours"
        case reportIntervalMinutes = "report_interval_minutes"
        case pqReportIntervalMinutes = "pq_report_interval_minutes"
        case enrolledAt = "enrolled_at"
    }
}

enum EnrollmentStore {
    static var path: URL {
        Config.supportDirectory.appendingPathComponent("enrollment.json")
    }

    static func load() -> Enrollment? {
        guard let data = try? Data(contentsOf: path) else {
            return nil
        }

        return try? JSONDecoder().decode(Enrollment.self, from: data)
    }

    static func save(_ enrollment: Enrollment) throws {
        let data = try JSONEncoder().encode(enrollment)

        try Config.ensureSupportDirectory()
        try data.write(to: path, options: [.atomic])
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: path.path
        )
    }

    static func clear() {
        try? FileManager.default.removeItem(at: path)
    }
}
