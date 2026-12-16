import Foundation

public struct PendingUpdate: Codable, Identifiable, Sendable {
    public let app: String
    public let appId: String
    public let logoUrl: String?
    public let installedVersion: String?
    public let latestVersion: String?
    public let deferralsLeft: Int
    public let deferUntil: Int?

    public var id: String { appId }

    enum CodingKeys: String, CodingKey {
        case app
        case appId = "app_id"
        case logoUrl = "logo_url"
        case installedVersion = "installed_version"
        case latestVersion = "latest_version"
        case deferralsLeft = "deferrals_left"
        case deferUntil = "defer_until"
    }
}

public struct RunSummary: Codable, Identifiable, Sendable {
    public let at: Int
    public let outcome: String
    public let installed: Int
    public let failed: Int
    public let detail: String?

    public var id: String { "\(at)-\(outcome)-\(installed)-\(failed)" }
}

public struct CatalogStatus: Codable, Sendable {
    public let source: String
    public let digest: String
    public let generatedAt: String?
    public let schemaVersion: Int
    public let loadedAt: Int

    enum CodingKeys: String, CodingKey {
        case source
        case digest
        case generatedAt = "generated_at"
        case schemaVersion = "schema_version"
        case loadedAt = "loaded_at"
    }
}

public struct ManagedApp: Codable, Identifiable, Sendable {
    public let app: String
    public let appId: String
    public let logoUrl: String?
    public let manager: String
    public let installedVersion: String?

    public var id: String { appId }

    enum CodingKeys: String, CodingKey {
        case app
        case appId = "app_id"
        case logoUrl = "logo_url"
        case manager
        case installedVersion = "installed_version"
    }
}

public struct AppSummary: Codable, Identifiable, Sendable {
    public let app: String
    public let appId: String
    public let logoUrl: String?
    public let manager: String
    public let installedVersion: String?
    public let latestVersion: String?
    public let status: String

    public var id: String { appId }

    enum CodingKeys: String, CodingKey {
        case app
        case appId = "app_id"
        case logoUrl = "logo_url"
        case manager
        case installedVersion = "installed_version"
        case latestVersion = "latest_version"
        case status
    }
}

public struct AppHistoryEntry: Codable, Identifiable, Sendable {
    public let at: Int
    public let outcome: String
    public let version: String?
    public let detail: String?

    public var id: String { "\(at)-\(outcome)-\(version ?? "")" }
}

public struct AppHistory: Codable, Identifiable, Sendable {
    public let app: String
    public let appId: String
    public let entries: [AppHistoryEntry]

    public var id: String { appId }

    enum CodingKeys: String, CodingKey {
        case app
        case appId = "app_id"
        case entries
    }
}

public struct PostureStatus: Codable, Sendable {
    public let osCurrent: Bool
    public let osInstalled: String
    public let osUpdate: String?
    public let appsCurrent: Bool
    public let pendingApps: Int
    public let filevault: Bool
    public let firewall: Bool
    public let sip: Bool

    enum CodingKeys: String, CodingKey {
        case osCurrent = "os_current"
        case osInstalled = "os_installed"
        case osUpdate = "os_update"
        case appsCurrent = "apps_current"
        case pendingApps = "pending_apps"
        case filevault
        case firewall
        case sip
    }
}

public struct StatusReport: Codable, Sendable {
    public let engineVersion: String
    public let lastRun: Int?
    public let pendingUpdates: [PendingUpdate]
    public let pendingCount: Int
    public let deferralsLeft: Int
    public let lastError: String?
    public let lastReport: Int?
    public let lastReportError: String?
    public let catalog: CatalogStatus?
    public let effectiveIntervalHours: Int
    public let lastCheck: Int?
    public let nextCheck: Int?
    public let apps: [AppSummary]
    public let managedApps: [ManagedApp]
    public let appHistory: [AppHistory]
    public let recentRuns: [RunSummary]
    public let posture: PostureStatus?

    public var isUpToDate: Bool { pendingCount == 0 }

    enum CodingKeys: String, CodingKey {
        case engineVersion = "engine_version"
        case lastRun = "last_run"
        case pendingUpdates = "pending_updates"
        case pendingCount = "pending_count"
        case deferralsLeft = "deferrals_left"
        case lastError = "last_error"
        case lastReport = "last_report"
        case lastReportError = "last_report_error"
        case catalog
        case effectiveIntervalHours = "effective_interval_hours"
        case lastCheck = "last_check"
        case nextCheck = "next_check"
        case apps
        case managedApps = "managed_apps"
        case appHistory = "app_history"
        case recentRuns = "recent_runs"
        case posture
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        engineVersion = try container.decode(String.self, forKey: .engineVersion)
        lastRun = try container.decodeIfPresent(Int.self, forKey: .lastRun)
        pendingUpdates = try container.decodeIfPresent([PendingUpdate].self, forKey: .pendingUpdates) ?? []
        pendingCount = try container.decodeIfPresent(Int.self, forKey: .pendingCount) ?? pendingUpdates.count
        deferralsLeft = try container.decodeIfPresent(Int.self, forKey: .deferralsLeft) ?? 0
        lastError = try container.decodeIfPresent(String.self, forKey: .lastError)
        lastReport = try container.decodeIfPresent(Int.self, forKey: .lastReport)
        lastReportError = try container.decodeIfPresent(String.self, forKey: .lastReportError)
        catalog = try container.decodeIfPresent(CatalogStatus.self, forKey: .catalog)
        effectiveIntervalHours = try container.decodeIfPresent(Int.self, forKey: .effectiveIntervalHours) ?? 0
        lastCheck = try container.decodeIfPresent(Int.self, forKey: .lastCheck)
        nextCheck = try container.decodeIfPresent(Int.self, forKey: .nextCheck)
        apps = try container.decodeIfPresent([AppSummary].self, forKey: .apps) ?? []
        managedApps = try container.decodeIfPresent([ManagedApp].self, forKey: .managedApps) ?? []
        appHistory = try container.decodeIfPresent([AppHistory].self, forKey: .appHistory) ?? []
        recentRuns = try container.decodeIfPresent([RunSummary].self, forKey: .recentRuns) ?? []
        posture = try container.decodeIfPresent(PostureStatus.self, forKey: .posture)
    }
}
