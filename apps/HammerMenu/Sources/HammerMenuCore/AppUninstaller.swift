import Foundation

public struct InstalledApp: Identifiable, Sendable, Equatable {
    public let id: String
    public let url: URL
    public let name: String
    public let bundleID: String?
    public let version: String?
    public let bytes: Int64
    public let isSystem: Bool

    public init(
        id: String,
        url: URL,
        name: String,
        bundleID: String?,
        version: String?,
        bytes: Int64,
        isSystem: Bool
    ) {
        self.id = id
        self.url = url
        self.name = name
        self.bundleID = bundleID
        self.version = version
        self.bytes = bytes
        self.isSystem = isSystem
    }
}

public struct AppLeftover: Identifiable, Sendable, Equatable {
    public let id: String
    public let url: URL
    public let title: String
    public let kind: String
    public let bytes: Int64

    public init(id: String, url: URL, title: String, kind: String, bytes: Int64) {
        self.id = id
        self.url = url
        self.title = title
        self.kind = kind
        self.bytes = bytes
    }
}

public struct AppUninstallPlan: Sendable, Equatable {
    public let app: InstalledApp
    public let leftovers: [AppLeftover]

    public init(app: InstalledApp, leftovers: [AppLeftover]) {
        self.app = app
        self.leftovers = leftovers
    }

    public var bytes: Int64 {
        app.bytes + leftovers.reduce(0) { $0 + $1.bytes }
    }
}

/// Reads installed apps and their user-level leftovers, then removes them.
/// It only touches app bundles inside the application roots and leftovers
/// inside the home folder. System apps are marked and never removed silently.
public struct AppUninstaller: Sendable {
    private let home: URL
    private let applicationRoots: [URL]

    public init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        applicationRoots: [URL]? = nil
    ) {
        let standardizedHome = home.standardizedFileURL
        self.home = standardizedHome
        self.applicationRoots = applicationRoots ?? [
            URL(fileURLWithPath: "/Applications"),
            standardizedHome.appendingPathComponent("Applications"),
        ]
    }

    public func installedApps(includeSizes: Bool = true) -> [InstalledApp] {
        let manager = FileManager.default
        var apps: [InstalledApp] = []

        for root in applicationRoots {
            guard let children = try? manager.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for child in children where child.pathExtension == "app" {
                guard let info = infoPlist(for: child) else {
                    continue
                }

                let bundleID = info["CFBundleIdentifier"] as? String
                let name = info["CFBundleDisplayName"] as? String
                    ?? info["CFBundleName"] as? String
                    ?? child.deletingPathExtension().lastPathComponent
                let version = info["CFBundleShortVersionString"] as? String

                apps.append(
                    InstalledApp(
                        id: child.path,
                        url: child,
                        name: name,
                        bundleID: bundleID,
                        version: version,
                        bytes: includeSizes ? allocatedSize(of: child) : 0,
                        isSystem: bundleID?.hasPrefix("com.apple.") == true
                            || child.path.hasPrefix("/System/")
                    )
                )
            }
        }

        return apps.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    /// Measure app bundles in parallel. Bounded concurrency keeps the disk
    /// from thrashing while the list is already visible.
    public func sizes(for apps: [InstalledApp], concurrency: Int = 6) async -> [String: Int64] {
        guard !apps.isEmpty else {
            return [:]
        }

        var sizes: [String: Int64] = [:]
        let limit = max(1, min(concurrency, apps.count))

        await withTaskGroup(of: (String, Int64).self) { group in
            var index = 0

            for _ in 0..<limit {
                let app = apps[index]
                index += 1
                group.addTask { (app.id, self.allocatedSize(of: app.url)) }
            }

            while let (id, bytes) = await group.next() {
                sizes[id] = bytes

                if index < apps.count {
                    let app = apps[index]
                    index += 1
                    group.addTask { (app.id, self.allocatedSize(of: app.url)) }
                }
            }
        }

        return sizes
    }

    /// Measure one app bundle. The list calls this only for rows that are
    /// visible, so opening the Uninstaller never waits for every app.
    public func size(of app: InstalledApp) -> Int64 {
        allocatedSize(of: app.url)
    }

    public func plan(for app: InstalledApp) -> AppUninstallPlan {
        let roots: [(URL, String)] = [
            (home.appendingPathComponent("Library/Application Support"), "Application Support"),
            (home.appendingPathComponent("Library/Caches"), "Caches"),
            (home.appendingPathComponent("Library/Preferences"), "Preferences"),
            (home.appendingPathComponent("Library/Saved Application State"), "Saved state"),
            (home.appendingPathComponent("Library/Logs"), "Logs"),
            (home.appendingPathComponent("Library/Containers"), "Container"),
            (home.appendingPathComponent("Library/HTTPStorages"), "HTTP storage"),
            (home.appendingPathComponent("Library/WebKit"), "WebKit"),
            (home.appendingPathComponent("Library/Cookies"), "Cookies"),
            (home.appendingPathComponent("Library/Application Scripts"), "App scripts"),
            (home.appendingPathComponent("Library/LaunchAgents"), "Launch agent"),
        ]

        var leftovers: [AppLeftover] = []
        var seen: Set<String> = []

        for (root, kind) in roots {
            guard let children = try? FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for child in children {
                let name = child.lastPathComponent

                guard matches(name: name, app: app) else {
                    continue
                }

                let values = try? child.resourceValues(forKeys: [.isSymbolicLinkKey])

                guard values?.isSymbolicLink != true else {
                    continue
                }

                guard seen.insert(child.path).inserted else {
                    continue
                }

                leftovers.append(
                    AppLeftover(
                        id: child.path,
                        url: child,
                        title: name,
                        kind: kind,
                        bytes: allocatedSize(of: child)
                    )
                )
            }
        }

        return AppUninstallPlan(
            app: app,
            leftovers: leftovers.sorted { $0.bytes > $1.bytes }
        )
    }

    public func remove(
        app: InstalledApp,
        leftovers: [AppLeftover],
        progress: (@Sendable (Double) -> Void)? = nil
    ) -> CleanupResult {
        let manager = FileManager.default
        let targets = [(app.url, true)] + leftovers.map { ($0.url, false) }
        let total = max(
            app.bytes + leftovers.reduce(0) { $0 + $1.bytes },
            1
        )
        var removedBytes: Int64 = 0
        var removedCount = 0
        var failedCount = 0

        for (url, isApp) in targets {
            let standardized = url.standardizedFileURL

            let allowed = isApp
                ? isInsideApplicationRoots(standardized)
                : isInsideHome(standardized)

            guard allowed else {
                failedCount += 1
                continue
            }

            let bytes = allocatedSize(of: standardized)

            do {
                try manager.removeItem(at: standardized)
                removedBytes += bytes
                removedCount += 1
            } catch {
                failedCount += 1
            }

            progress?(min(1, Double(removedBytes) / Double(total)))
        }

        progress?(1)

        return CleanupResult(
            removedBytes: removedBytes,
            removedCount: removedCount,
            failedCount: failedCount
        )
    }

    private func matches(name: String, app: InstalledApp) -> Bool {
        if let bundleID = app.bundleID, !bundleID.isEmpty {
            if name == bundleID || name.hasPrefix(bundleID + ".") {
                return true
            }
        }

        let normalized = app.name.replacingOccurrences(of: " ", with: "")

        return name == app.name
            || name == app.name + ".plist"
            || name == app.name + ".savedState"
            || name == normalized
            || name == normalized + ".plist"
    }

    private func infoPlist(for app: URL) -> [String: Any]? {
        let plist = app.appendingPathComponent("Contents/Info.plist")

        guard let data = try? Data(contentsOf: plist) else {
            return nil
        }

        return try? PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
        ) as? [String: Any]
    }

    private func allocatedSize(of url: URL) -> Int64 {
        let keys: [URLResourceKey] = [
            .isDirectoryKey,
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .totalFileAllocatedSizeKey,
            .fileSizeKey,
        ]

        guard let values = try? url.resourceValues(forKeys: Set(keys)) else {
            return 0
        }

        if values.isDirectory != true {
            if let allocated = values.totalFileAllocatedSize {
                return Int64(allocated)
            }

            return Int64(values.fileSize ?? 0)
        }

        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in true }
        ) else {
            return 0
        }

        var total: Int64 = 0

        for case let child as URL in enumerator {
            guard let childValues = try? child.resourceValues(forKeys: Set(keys)) else {
                continue
            }

            guard childValues.isSymbolicLink != true, childValues.isRegularFile == true else {
                continue
            }

            if let allocated = childValues.totalFileAllocatedSize {
                total += Int64(allocated)
            } else if let size = childValues.fileSize {
                total += Int64(size)
            }
        }

        return total
    }

    private func isInsideApplicationRoots(_ url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path

        guard !path.hasPrefix("/System/") else {
            return false
        }

        return applicationRoots.contains { root in
            let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.path
            return path.hasPrefix(rootPath + "/")
        }
    }

    private func isInsideHome(_ url: URL) -> Bool {
        let homePath = home.resolvingSymlinksInPath().standardizedFileURL.path
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path

        return path != homePath && path.hasPrefix(homePath + "/")
    }
}
