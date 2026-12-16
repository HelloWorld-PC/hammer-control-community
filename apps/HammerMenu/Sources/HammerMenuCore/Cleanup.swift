import Foundation

/// A single row in the cleanup list. `targets` holds the exact files and
/// folders that are removed when the row is cleaned, so a blind cleanup can
/// take only the old files inside a cache folder and leave the rest alone.
public struct CleanupItem: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let url: URL
    public let bytes: Int64
    public let targets: [URL]
    /// A short safety note shown under the row, for example the newer build
    /// that stays installed.
    public let note: String?

    public init(
        id: String,
        title: String,
        url: URL,
        bytes: Int64,
        targets: [URL],
        note: String? = nil
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.bytes = bytes
        self.targets = targets
        self.note = note
    }
}

public struct CleanupCategory: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let detail: String
    public let systemImage: String
    /// Blind cleanup may clear this category without asking.
    public let isBlindSafe: Bool
    public let group: CleanupGroup
    public let items: [CleanupItem]

    public init(
        id: String,
        title: String,
        detail: String,
        systemImage: String,
        isBlindSafe: Bool,
        group: CleanupGroup = .system,
        items: [CleanupItem]
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.systemImage = systemImage
        self.isBlindSafe = isBlindSafe
        self.group = group
        self.items = items
    }

    public var bytes: Int64 {
        items.reduce(0) { $0 + $1.bytes }
    }
}

public struct CleanupScan: Sendable, Equatable {
    public let preset: CleanupPreset
    public let categories: [CleanupCategory]

    public init(preset: CleanupPreset, categories: [CleanupCategory]) {
        self.preset = preset
        self.categories = categories
    }

    public var bytes: Int64 {
        categories.reduce(0) { $0 + $1.bytes }
    }

    public var itemCount: Int {
        categories.reduce(0) { $0 + $1.items.count }
    }

    public func category(_ id: String) -> CleanupCategory? {
        categories.first { $0.id == id }
    }
}

public struct CleanupResult: Sendable, Equatable {
    public let removedBytes: Int64
    public let removedCount: Int
    public let failedCount: Int

    public init(removedBytes: Int64, removedCount: Int, failedCount: Int) {
        self.removedBytes = removedBytes
        self.removedCount = removedCount
        self.failedCount = failedCount
    }
}

public struct DiskSpace: Sendable, Equatable {
    public let totalBytes: Int64
    public let freeBytes: Int64

    public init(totalBytes: Int64, freeBytes: Int64) {
        self.totalBytes = totalBytes
        self.freeBytes = freeBytes
    }

    public static func current() -> DiskSpace? {
        guard
            let values = try? FileManager.default.attributesOfFileSystem(
                forPath: NSHomeDirectory()
            ),
            let total = values[.systemSize] as? NSNumber,
            let free = values[.systemFreeSize] as? NSNumber
        else {
            return nil
        }

        return DiskSpace(totalBytes: total.int64Value, freeBytes: free.int64Value)
    }
}

public enum CleanupGroup: String, Sendable, CaseIterable, Hashable {
    case system
    case developer
    case trash

    public var title: String {
        switch self {
        case .system:
            return "System"
        case .developer:
            return "Developer"
        case .trash:
            return "Trash"
        }
    }
}

public enum CleanupPreset: String, Sendable, CaseIterable {
    /// Caches, logs and build leftovers only. Trash and personal files stay.
    case blind
    /// Everything, including Trash and Xcode archives.
    case manual
}

/// Finds reclaimable files under the user's home folder and removes them.
/// Nothing outside the home folder is ever touched.
public struct CleanupScanner: Sendable {
    /// Files newer than this are left alone by the blind preset.
    public static let blindMinimumAge: TimeInterval = 7 * 24 * 60 * 60

    private let home: URL
    private let temporary: URL

    public init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        temporary: URL = FileManager.default.temporaryDirectory
    ) {
        self.home = home.standardizedFileURL
        self.temporary = temporary.standardizedFileURL
    }

    /// OpenCode keeps one workspace per session under the user's temp folder.
    /// They are disposable once the session is over.
    private var openCodeRoot: URL {
        temporary.appendingPathComponent("opencode", isDirectory: true)
    }

    public func scan(preset: CleanupPreset) -> CleanupScan {
        let now = Date()
        let categories = specs(preset: preset).compactMap { spec -> CleanupCategory? in
            let items: [CleanupItem]

            switch spec.kind {
            case .children:
                items = spec.roots.flatMap { root in
                    scanRoot(
                        root,
                        minimumAge: spec.minimumAge,
                        excludes: spec.excludes,
                        now: now
                    )
                }
            case .simulatorDevices:
                items = spec.roots.flatMap { root in
                    scanRoot(
                        root,
                        minimumAge: 0,
                        excludes: [],
                        now: now,
                        title: simulatorTitle
                    )
                }
            case .docker:
                items = spec.roots.flatMap { root in
                    scanRoot(
                        root,
                        minimumAge: 0,
                        excludes: [],
                        now: now,
                        title: dockerTitle
                    )
                }
            case .nodeModules:
                items = scanNodeModules(roots: spec.roots)
            case .agedChildren:
                items = spec.roots.flatMap {
                    scanAgedChildren($0, minimumAge: spec.minimumAge, now: now)
                }
            case .rustTargets:
                items = scanRustTargets(roots: spec.roots)
            case .jetbrainsOld:
                items = spec.roots.flatMap(scanJetBrainsInstalls)
            case .nodeVersions:
                items = spec.roots.flatMap(scanNodeVersions)
            case .rustToolchains:
                items = spec.roots.flatMap(scanRustToolchains)
            case .podcastDownloads:
                items = spec.roots.flatMap(scanPodcastDownloads)
            }

            let sorted = items.sorted { $0.bytes > $1.bytes }

            guard !sorted.isEmpty else {
                return nil
            }

            return CleanupCategory(
                id: spec.id,
                title: spec.title,
                detail: spec.detail,
                systemImage: spec.systemImage,
                isBlindSafe: spec.isBlindSafe,
                group: spec.group,
                items: sorted
            )
        }

        return CleanupScan(preset: preset, categories: categories)
    }

    public func clean(
        _ items: [CleanupItem],
        progress: (@Sendable (Double) -> Void)? = nil
    ) -> CleanupResult {
        let manager = FileManager.default
        let total = max(items.reduce(0) { $0 + $1.bytes }, 1)
        var removedBytes: Int64 = 0
        var removedCount = 0
        var failedCount = 0

        for item in items {
            for target in item.targets {
                let url = target.standardizedFileURL

                guard isInsideHome(url) || isInsideOpenCodeTemp(url) else {
                    failedCount += 1
                    continue
                }

                let bytes = size(of: url)

                do {
                    try manager.removeItem(at: url)
                    removedBytes += bytes
                    removedCount += 1
                } catch {
                    failedCount += 1
                }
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

    // MARK: - Categories

    private enum Kind {
        case children
        case nodeModules
        case simulatorDevices
        case docker
        case agedChildren
        case rustTargets
        case jetbrainsOld
        case nodeVersions
        case rustToolchains
        case podcastDownloads
    }

    private struct Spec {
        let id: String
        let title: String
        let detail: String
        let systemImage: String
        let isBlindSafe: Bool
        let roots: [URL]
        let minimumAge: TimeInterval
        let excludes: Set<String>
        var kind: Kind = .children
        var group: CleanupGroup = .system
    }

    private func specs(preset: CleanupPreset) -> [Spec] {
        let blind = preset == .blind
        let cacheAge = blind ? Self.blindMinimumAge : 0

        var specs: [Spec] = [
            Spec(
                id: "caches",
                title: "App caches",
                detail: "Temporary files apps rebuild on their own.",
                systemImage: "shippingbox",
                isBlindSafe: true,
                roots: [home.appendingPathComponent("Library/Caches")],
                minimumAge: cacheAge,
                excludes: ["Homebrew", "Yarn", "pip"]
            ),
            Spec(
                id: "logs",
                title: "Logs",
                detail: "Old diagnostic logs from apps and helpers.",
                systemImage: "doc.text",
                isBlindSafe: true,
                roots: [home.appendingPathComponent("Library/Logs")],
                minimumAge: cacheAge,
                excludes: []
            ),
            Spec(
                id: "derived-data",
                title: "Xcode build data",
                detail: "DerivedData that Xcode rebuilds on demand.",
                systemImage: "hammer",
                isBlindSafe: true,
                roots: [home.appendingPathComponent("Library/Developer/Xcode/DerivedData")],
                minimumAge: 0,
                excludes: [],
                group: .developer
            ),
            Spec(
                id: "package-caches",
                title: "Package caches",
                detail: "Downloaded packages from Homebrew, npm, Yarn, pip, Cargo, Gradle and Maven.",
                systemImage: "shippingbox.and.arrow.backward",
                isBlindSafe: true,
                roots: [
                    home.appendingPathComponent("Library/Caches/Homebrew"),
                    home.appendingPathComponent("Library/Caches/Yarn"),
                    home.appendingPathComponent("Library/Caches/pip"),
                    home.appendingPathComponent(".npm/_cacache"),
                    home.appendingPathComponent(".cargo/registry/cache"),
                    home.appendingPathComponent(".gradle/caches"),
                    home.appendingPathComponent(".m2/repository"),
                    home.appendingPathComponent(".nvm/.cache"),
                    home.appendingPathComponent(".rustup/downloads"),
                    home.appendingPathComponent(".rustup/tmp"),
                ],
                minimumAge: 0,
                excludes: [],
                group: .developer
            ),
            Spec(
                id: "opencode-temp",
                title: "OpenCode workspaces",
                detail: "Temporary working folders from past OpenCode sessions. Active and recent folders are kept.",
                systemImage: "terminal",
                isBlindSafe: true,
                roots: [openCodeRoot],
                minimumAge: blind ? Self.blindMinimumAge : 3 * 24 * 60 * 60,
                excludes: [],
                kind: .agedChildren,
                group: .developer
            ),
        ]

        guard !blind else {
            return specs
        }

        specs.append(contentsOf: [
            Spec(
                id: "device-support",
                title: "iOS device support",
                detail: "Debug symbols for iOS versions you may no longer use.",
                systemImage: "iphone",
                isBlindSafe: false,
                roots: [home.appendingPathComponent("Library/Developer/Xcode/iOS DeviceSupport")],
                minimumAge: 0,
                excludes: [],
                group: .developer
            ),
            Spec(
                id: "archives",
                title: "Xcode archives",
                detail: "Past builds kept for export and symbolication.",
                systemImage: "archivebox",
                isBlindSafe: false,
                roots: [home.appendingPathComponent("Library/Developer/Xcode/Archives")],
                minimumAge: 0,
                excludes: [],
                group: .developer
            ),
            Spec(
                id: "simulator-devices",
                title: "Simulator devices",
                detail: "Simulator devices and their data. Xcode recreates them when needed.",
                systemImage: "iphone.gen3",
                isBlindSafe: false,
                roots: [home.appendingPathComponent("Library/Developer/CoreSimulator/Devices")],
                minimumAge: 0,
                excludes: [],
                kind: .simulatorDevices,
                group: .developer
            ),
            Spec(
                id: "simulator-runtimes",
                title: "Simulator runtimes",
                detail: "Downloaded simulator runtimes. Xcode can download them again.",
                systemImage: "square.stack.3d.up",
                isBlindSafe: false,
                roots: [home.appendingPathComponent("Library/Developer/CoreSimulator/Profiles/Runtimes")],
                minimumAge: 0,
                excludes: [],
                group: .developer
            ),
            Spec(
                id: "docker",
                title: "Docker data",
                detail: "Every Docker image, container and volume. Docker recreates the disk image on next start.",
                systemImage: "shippingbox.fill",
                isBlindSafe: false,
                roots: [home.appendingPathComponent("Library/Containers/com.docker.docker/Data/vms/0/data")],
                minimumAge: 0,
                excludes: [],
                kind: .docker,
                group: .developer
            ),
            Spec(
                id: "node-modules",
                title: "node_modules",
                detail: "Dependencies inside your projects. npm, yarn or pnpm installs them again.",
                systemImage: "curlybraces",
                isBlindSafe: false,
                roots: [
                    home.appendingPathComponent("Development"),
                    home.appendingPathComponent("Developer"),
                    home.appendingPathComponent("Projects"),
                    home.appendingPathComponent("Code"),
                    home.appendingPathComponent("src"),
                    home.appendingPathComponent("dev"),
                ],
                minimumAge: 0,
                excludes: [],
                kind: .nodeModules,
                group: .developer
            ),
            Spec(
                id: "rust-targets",
                title: "Rust build folders",
                detail: "Cargo target folders from past builds. Cargo rebuilds them on the next build.",
                systemImage: "hammer",
                isBlindSafe: false,
                roots: [
                    home.appendingPathComponent("Development"),
                    home.appendingPathComponent("Developer"),
                    home.appendingPathComponent("Projects"),
                    home.appendingPathComponent("Code"),
                    home.appendingPathComponent("src"),
                    home.appendingPathComponent("dev"),
                ],
                minimumAge: 0,
                excludes: [],
                kind: .rustTargets,
                group: .developer
            ),
            Spec(
                id: "jetbrains-old",
                title: "Old JetBrains IDEs",
                detail: "Previous JetBrains Toolbox builds. The newest build of each product and channel stays.",
                systemImage: "chevron.left.forwardslash.chevron.right",
                isBlindSafe: false,
                roots: [
                    home.appendingPathComponent(
                        "Library/Application Support/JetBrains/Toolbox/apps"
                    ),
                ],
                minimumAge: 0,
                excludes: [],
                kind: .jetbrainsOld,
                group: .developer
            ),
            Spec(
                id: "claude-vm",
                title: "Claude sandbox",
                detail: "Claude's local VM bundle. Claude downloads it again when it needs the sandbox.",
                systemImage: "sparkles",
                isBlindSafe: false,
                roots: [
                    home.appendingPathComponent("Library/Application Support/Claude/vm_bundles"),
                ],
                minimumAge: 0,
                excludes: ["warm"],
                group: .developer
            ),
            Spec(
                id: "node-versions",
                title: "Old Node versions",
                detail: "Node versions other than your nvm default and the newest installed one.",
                systemImage: "curlybraces",
                isBlindSafe: false,
                roots: [home.appendingPathComponent(".nvm/versions/node")],
                minimumAge: 0,
                excludes: [],
                kind: .nodeVersions,
                group: .developer
            ),
            Spec(
                id: "rust-toolchains",
                title: "Old Rust toolchains",
                detail: "Rust toolchains other than your default, the release channels and the newest version.",
                systemImage: "hammer",
                isBlindSafe: false,
                roots: [home.appendingPathComponent(".rustup/toolchains")],
                minimumAge: 0,
                excludes: [],
                kind: .rustToolchains,
                group: .developer
            ),
            Spec(
                id: "podcast-downloads",
                title: "Podcast downloads",
                detail: "Downloaded podcast episodes. Podcasts downloads them again when you play an episode.",
                systemImage: "waveform",
                isBlindSafe: false,
                roots: [
                    home.appendingPathComponent(
                        "Library/Group Containers/243LU875E5.groups.com.apple.podcasts"
                    ),
                    home.appendingPathComponent("Library/Containers/com.apple.podcasts/Data"),
                ],
                minimumAge: 0,
                excludes: [],
                kind: .podcastDownloads,
                group: .system
            ),
            Spec(
                id: "trash",
                title: "Trash",
                detail: "Items already in the Trash. Emptying it is permanent.",
                systemImage: "trash",
                isBlindSafe: false,
                roots: [home.appendingPathComponent(".Trash")],
                minimumAge: 0,
                excludes: [],
                group: .trash
            ),
        ])

        return specs
    }

    // MARK: - Scanning

    private func scanRoot(
        _ root: URL,
        minimumAge: TimeInterval,
        excludes: Set<String>,
        now: Date,
        title: (URL) -> String = { $0.lastPathComponent }
    ) -> [CleanupItem] {
        let manager = FileManager.default

        guard let children = try? manager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: []
        ) else {
            return []
        }

        var items: [CleanupItem] = []

        for child in children {
            let name = child.lastPathComponent

            guard !excludes.contains(name) else {
                continue
            }

            let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])

            guard values?.isSymbolicLink != true else {
                continue
            }

            if values?.isDirectory == true {
                if minimumAge > 0 {
                    let cutoff = now.addingTimeInterval(-minimumAge)
                    let targets = files(in: child, olderThan: cutoff)
                    let bytes = targets.reduce(Int64(0)) { $0 + size(of: $1) }

                    guard !targets.isEmpty, bytes > 0 else {
                        continue
                    }

                    items.append(
                        CleanupItem(
                            id: child.path,
                            title: title(child),
                            url: child,
                            bytes: bytes,
                            targets: targets
                        )
                    )
                } else {
                    let bytes = size(of: child)

                    guard bytes > 0 else {
                        continue
                    }

                    items.append(
                        CleanupItem(
                            id: child.path,
                            title: title(child),
                            url: child,
                            bytes: bytes,
                            targets: [child]
                        )
                    )
                }
            } else {
                let modified = (try? child.resourceValues(forKeys: [.contentModificationDateKey]))
                    .flatMap(\.contentModificationDate) ?? .distantPast

                guard now.timeIntervalSince(modified) >= minimumAge else {
                    continue
                }

                let bytes = size(of: child)

                guard bytes > 0 else {
                    continue
                }

                items.append(
                    CleanupItem(
                        id: child.path,
                        title: title(child),
                        url: child,
                        bytes: bytes,
                        targets: [child]
                    )
                )
            }
        }

        return items
    }

    private func scanNodeModules(roots: [URL], maxDepth: Int = 6) -> [CleanupItem] {        let manager = FileManager.default
        var items: [CleanupItem] = []

        for root in roots {
            guard manager.fileExists(atPath: root.path) else {
                continue
            }

            guard let enumerator = manager.enumerator(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles],
                errorHandler: { _, _ in true }
            ) else {
                continue
            }

            for case let url as URL in enumerator {
                let depth = url.pathComponents.count - root.pathComponents.count

                if depth > maxDepth {
                    enumerator.skipDescendants()
                    continue
                }

                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])

                guard values?.isSymbolicLink != true, values?.isDirectory == true else {
                    continue
                }

                guard url.lastPathComponent == "node_modules" else {
                    continue
                }

                enumerator.skipDescendants()

                let bytes = allocatedSize(of: url)

                guard bytes > 0 else {
                    continue
                }

                let project = url.deletingLastPathComponent().lastPathComponent

                items.append(
                    CleanupItem(
                        id: url.path,
                        title: "\(project)/node_modules",
                        url: url,
                        bytes: bytes,
                        targets: [url],
                        note: "npm, yarn or pnpm installs it again."
                    )
                )
            }
        }

        return items
    }

    /// Whole folders that are safe to remove once their own modification date
    /// is old enough. Used for disposable session workspaces.
    private func scanAgedChildren(
        _ root: URL,
        minimumAge: TimeInterval,
        now: Date
    ) -> [CleanupItem] {
        let manager = FileManager.default

        guard let children = try? manager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey],
            options: []
        ) else {
            return []
        }

        var items: [CleanupItem] = []

        for child in children {
            let values = try? child.resourceValues(
                forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]
            )

            guard values?.isSymbolicLink != true, values?.isDirectory == true else {
                continue
            }

            let modified = values?.contentModificationDate ?? .distantPast

            guard now.timeIntervalSince(modified) >= minimumAge else {
                continue
            }

            let bytes = allocatedSize(of: child)

            guard bytes > 0 else {
                continue
            }

            items.append(
                CleanupItem(
                    id: child.path,
                    title: child.lastPathComponent,
                    url: child,
                    bytes: bytes,
                    targets: [child],
                    note: "Recent workspaces are kept."
                )
            )
        }

        return items
    }

    /// Cargo target folders are marked by `.rustc_info.json`. Stop at each
    /// target so nested build output is not counted twice.
    private func scanRustTargets(roots: [URL], maxDepth: Int = 6) -> [CleanupItem] {
        let manager = FileManager.default
        var items: [CleanupItem] = []

        for root in roots {
            guard manager.fileExists(atPath: root.path) else {
                continue
            }

            guard let enumerator = manager.enumerator(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles],
                errorHandler: { _, _ in true }
            ) else {
                continue
            }

            for case let url as URL in enumerator {
                let depth = url.pathComponents.count - root.pathComponents.count

                if depth > maxDepth {
                    enumerator.skipDescendants()
                    continue
                }

                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])

                guard values?.isSymbolicLink != true, values?.isDirectory == true else {
                    continue
                }

                guard url.lastPathComponent == "target" else {
                    continue
                }

                enumerator.skipDescendants()

                guard
                    manager.fileExists(
                        atPath: url.appendingPathComponent(".rustc_info.json").path
                    )
                else {
                    continue
                }

                let bytes = allocatedSize(of: url)

                guard bytes > 0 else {
                    continue
                }

                let project = url.deletingLastPathComponent().lastPathComponent

                items.append(
                    CleanupItem(
                        id: url.path,
                        title: "\(project)/target",
                        url: url,
                        bytes: bytes,
                        targets: [url],
                        note: "Cargo rebuilds it on the next build."
                    )
                )
            }
        }

        return items
    }

    /// JetBrains Toolbox stores one folder per build under
    /// `apps/<Product>/<channel>/<build>`. Keep the newest build in every
    /// product and channel and list the older ones.
    private func scanJetBrainsInstalls(_ root: URL) -> [CleanupItem] {
        let manager = FileManager.default

        guard let products = try? manager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var items: [CleanupItem] = []

        for product in products {
            let values = try? product.resourceValues(
                forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
            )

            guard values?.isDirectory == true, values?.isSymbolicLink != true else {
                continue
            }

            let name = product.lastPathComponent

            if name == "Toolbox" {
                items += oldJetBrainsBuilds(
                    in: product.appendingPathComponent("self", isDirectory: true),
                    product: "JetBrains Toolbox"
                )
                continue
            }

            guard let channels = try? manager.contentsOfDirectory(
                at: product,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            let display = jetBrainsDisplayName(name)

            for channel in channels where channel.lastPathComponent.hasPrefix("ch-") {
                items += oldJetBrainsBuilds(in: channel, product: display)
            }
        }

        return items
    }

    private func oldJetBrainsBuilds(in channel: URL, product: String) -> [CleanupItem] {
        let manager = FileManager.default

        guard let entries = try? manager.contentsOfDirectory(
            at: channel,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let builds = entries.filter { entry in
            let values = try? entry.resourceValues(
                forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
            )

            return values?.isDirectory == true && values?.isSymbolicLink != true
        }

        guard builds.count > 1 else {
            return []
        }

        let sorted = builds.sorted {
            isOlderVersion($0.lastPathComponent, than: $1.lastPathComponent)
        }

        let newest = sorted.last

        return sorted.dropLast().compactMap { build in
            let bytes = allocatedSize(of: build)

            guard bytes > 0 else {
                return nil
            }

            return CleanupItem(
                id: build.path,
                title: "\(product) \(build.lastPathComponent)",
                url: build,
                bytes: bytes,
                targets: [build],
                note: newest.map { "Newer build \($0.lastPathComponent) stays installed." }
            )
        }
    }

    private func isOlderVersion(_ lhs: String, than rhs: String) -> Bool {
        let left = versionParts(lhs)
        let right = versionParts(rhs)

        for (a, b) in zip(left, right) where a != b {
            return a < b
        }

        return left.count < right.count
    }

    private func versionParts(_ value: String) -> [Int] {
        let cleaned = value.hasPrefix("v") ? String(value.dropFirst()) : value

        return cleaned.split(separator: ".").map { part in
            Int(part.prefix { $0.isNumber }) ?? 0
        }
    }

    private func jetBrainsDisplayName(_ name: String) -> String {
        let names = [
            "aqua": "Aqua",
            "clion": "CLion",
            "datagrip": "DataGrip",
            "dataspell": "DataSpell",
            "fleet": "Fleet",
            "goland": "GoLand",
            "intellij": "IntelliJ IDEA",
            "phpstorm": "PhpStorm",
            "pycharm": "PyCharm",
            "rider": "Rider",
            "rubymine": "RubyMine",
            "rustrover": "RustRover",
            "webstorm": "WebStorm",
        ]

        if let display = names[name.lowercased()] {
            return display
        }

        return name.prefix(1).uppercased() + String(name.dropFirst())
    }

    /// Keep the nvm default alias and the newest installed version. Every
    /// other version is listed for manual removal.
    private func scanNodeVersions(_ root: URL) -> [CleanupItem] {
        let manager = FileManager.default

        guard let entries = try? manager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let versions = entries.filter { entry in
            let values = try? entry.resourceValues(
                forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
            )

            return values?.isDirectory == true
                && values?.isSymbolicLink != true
                && entry.lastPathComponent.hasPrefix("v")
        }

        guard versions.count > 1 else {
            return []
        }

        let names = versions.map(\.lastPathComponent)
        var keep = Set<String>()

        let newest = names.max(by: { isOlderVersion($0, than: $1) })

        if let newest {
            keep.insert(newest)
        }

        let aliasURL = home.appendingPathComponent(".nvm/alias/default")
        let alias = (try? String(contentsOf: aliasURL, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if !alias.isEmpty, !alias.contains("/") {
            let normalized = alias.hasPrefix("v") ? String(alias.dropFirst()) : alias

            for name in names {
                let version = name.dropFirst()

                if version == normalized || version.hasPrefix(normalized + ".") {
                    keep.insert(name)
                }
            }
        }

        return versions.compactMap { version in
            let name = version.lastPathComponent

            guard !keep.contains(name) else {
                return nil
            }

            let bytes = allocatedSize(of: version)

            guard bytes > 0 else {
                return nil
            }

            return CleanupItem(
                id: version.path,
                title: "Node \(name.dropFirst())",
                url: version,
                bytes: bytes,
                targets: [version],
                note: newest.map { "Newer Node \($0.dropFirst()) stays installed." }
            )
        }
    }

    /// Keep the default toolchain, the release channels and the newest numeric
    /// toolchain. Other pinned versions are listed for manual removal.
    private func scanRustToolchains(_ root: URL) -> [CleanupItem] {
        let manager = FileManager.default

        guard let entries = try? manager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let toolchains = entries.filter { entry in
            let values = try? entry.resourceValues(
                forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
            )

            return values?.isDirectory == true && values?.isSymbolicLink != true
        }

        guard toolchains.count > 1 else {
            return []
        }

        let names = toolchains.map(\.lastPathComponent)
        var keep = Set<String>()

        let settingsURL = home.appendingPathComponent(".rustup/settings.toml")
        let settings = (try? String(contentsOf: settingsURL, encoding: .utf8)) ?? ""
        let defaultToolchain = settings
            .split(separator: "\n")
            .first { $0.hasPrefix("default_toolchain") }?
            .split(separator: "\"")
            .dropFirst()
            .first
            .map(String.init)

        if let defaultToolchain {
            keep.insert(defaultToolchain)
        }

        for name in names where name.hasPrefix("stable")
            || name.hasPrefix("beta")
            || name.hasPrefix("nightly")
        {
            keep.insert(name)
        }

        let numeric = names.filter { (versionParts($0).first ?? 0) > 0 }
        let newestNumeric = numeric.max(by: { isOlderVersion($0, than: $1) })

        if let newestNumeric {
            keep.insert(newestNumeric)
        }

        return toolchains.compactMap { toolchain in
            let name = toolchain.lastPathComponent

            guard !keep.contains(name) else {
                return nil
            }

            let bytes = allocatedSize(of: toolchain)

            guard bytes > 0 else {
                return nil
            }

            let parts = versionParts(name)
            let title = parts.count >= 2 ? "Rust \(parts[0]).\(parts[1])" : "Rust \(name)"

            return CleanupItem(
                id: toolchain.path,
                title: title,
                url: toolchain,
                bytes: bytes,
                targets: [toolchain],
                note: newestNumeric.map { "Newer Rust \($0) stays installed." }
                    ?? "Your default toolchain stays installed."
            )
        }
    }

    /// Podcasts keeps downloaded episodes inside its group container. Only
    /// media files are listed, never the library database or subscriptions.
    private func scanPodcastDownloads(_ root: URL) -> [CleanupItem] {
        let manager = FileManager.default
        let extensions: Set<String> = ["mp3", "m4a", "aac", "aiff", "wav", "mp4"]
        let minimumBytes: Int64 = 10 * 1_000_000

        guard manager.fileExists(atPath: root.path) else {
            return []
        }

        guard let enumerator = manager.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
            options: [.skipsHiddenFiles],
            errorHandler: { _, _ in true }
        ) else {
            return []
        }

        var items: [CleanupItem] = []

        for case let url as URL in enumerator {
            guard extensions.contains(url.pathExtension.lowercased()) else {
                continue
            }

            let values = try? url.resourceValues(
                forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
            )

            guard values?.isRegularFile == true, values?.isSymbolicLink != true else {
                continue
            }

            let bytes = Int64(values?.fileSize ?? 0)

            guard bytes >= minimumBytes else {
                continue
            }

            let relative = url.path.replacingOccurrences(of: root.path + "/", with: "")

            items.append(
                CleanupItem(
                    id: url.path,
                    title: relative,
                    url: url,
                    bytes: bytes,
                    targets: [url]
                )
            )
        }

        return items
    }

    private func simulatorTitle(_ url: URL) -> String {
        let plist = url.appendingPathComponent("device.plist")

        guard
            let data = try? Data(contentsOf: plist),
            let values = try? PropertyListSerialization.propertyList(
                from: data,
                options: [],
                format: nil
            ) as? [String: Any]
        else {
            return url.lastPathComponent
        }

        let name = values["name"] as? String ?? url.lastPathComponent
        let runtime = (values["runtime"] as? String)
            .flatMap { $0.split(separator: ".").last.map(String.init) }
            .map { $0.replacingOccurrences(of: "-", with: " ") }

        guard let runtime, !runtime.isEmpty else {
            return name
        }

        return "\(name) · \(runtime)"
    }

    private func dockerTitle(_ url: URL) -> String {
        url.lastPathComponent == "Docker.raw" ? "Docker disk image" : url.lastPathComponent
    }

    private func files(in directory: URL, olderThan cutoff: Date) -> [URL] {
        let keys: [URLResourceKey] = [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .contentModificationDateKey,
        ]

        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in true }
        ) else {
            return []
        }

        var result: [URL] = []

        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else {
                continue
            }

            guard values.isSymbolicLink != true, values.isRegularFile == true else {
                continue
            }

            if let modified = values.contentModificationDate, modified > cutoff {
                continue
            }

            result.append(url)
        }

        return result
    }

    private func size(of url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [
            .isDirectoryKey,
            .totalFileAllocatedSizeKey,
            .fileSizeKey,
        ])

        if values?.isDirectory == true {
            return allocatedSize(of: url)
        }

        if let allocated = values?.totalFileAllocatedSize {
            return Int64(allocated)
        }

        if let size = values?.fileSize {
            return Int64(size)
        }

        return 0
    }

    private func allocatedSize(of directory: URL) -> Int64 {
        let keys: [URLResourceKey] = [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .totalFileAllocatedSizeKey,
            .fileSizeKey,
        ]

        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in true }
        ) else {
            return 0
        }

        var total: Int64 = 0

        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else {
                continue
            }

            guard values.isSymbolicLink != true, values.isRegularFile == true else {
                continue
            }

            if let allocated = values.totalFileAllocatedSize {
                total += Int64(allocated)
            } else if let size = values.fileSize {
                total += Int64(size)
            }
        }

        return total
    }

    private func isInsideHome(_ url: URL) -> Bool {
        let path = url.path
        let homePath = home.path

        return path != homePath && path.hasPrefix(homePath + "/")
    }

    /// The only path outside the home folder that cleanup may touch.
    private func isInsideOpenCodeTemp(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let root = openCodeRoot.standardizedFileURL.path

        return path != root && path.hasPrefix(root + "/")
    }
}
