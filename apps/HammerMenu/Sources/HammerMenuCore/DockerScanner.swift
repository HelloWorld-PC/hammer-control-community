import Foundation

private final class DockerDataBox: @unchecked Sendable {
    var data = Data()
}

public enum DockerResourceKind: String, Sendable, CaseIterable {
    case image
    case container
    case volume
    case buildCache
    case diskImage

    public var title: String {
        switch self {
        case .image:
            return "Images"
        case .container:
            return "Containers"
        case .volume:
            return "Volumes"
        case .buildCache:
            return "Build cache"
        case .diskImage:
            return "Disk image"
        }
    }

    public var systemImage: String {
        switch self {
        case .image:
            return "shippingbox"
        case .container:
            return "cube.box"
        case .volume:
            return "externaldrive"
        case .buildCache:
            return "hammer"
        case .diskImage:
            return "externaldrive.fill"
        }
    }
}

public struct DockerResource: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let bytes: Int64
    public let kind: DockerResourceKind
    public let isRunning: Bool
    public let isDangling: Bool
    public let project: String?
    public let service: String?

    public init(
        id: String,
        title: String,
        subtitle: String,
        bytes: Int64,
        kind: DockerResourceKind,
        isRunning: Bool = false,
        isDangling: Bool = false,
        project: String? = nil,
        service: String? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.bytes = bytes
        self.kind = kind
        self.isRunning = isRunning
        self.isDangling = isDangling
        self.project = project
        self.service = service
    }

    public var projectName: String {
        if kind == .buildCache {
            return "Build cache"
        }

        if kind == .diskImage {
            return "Docker disk image"
        }

        return project ?? "Standalone"
    }

    /// Build cache is removed with a single prune, so every cache row shares
    /// one id and one removal command.
    public var isSelectable: Bool {
        !isRunning
    }
}

public struct DockerProject: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let resources: [DockerResource]

    public init(name: String, resources: [DockerResource]) {
        self.id = name
        self.name = name
        self.resources = resources
    }

    public var bytes: Int64 {
        resources.reduce(0) { $0 + $1.bytes }
    }

    public var runningCount: Int {
        resources.filter { $0.isRunning }.count
    }

    public var containsOnlyBuildCache: Bool {
        resources.allSatisfy { $0.kind == .buildCache }
    }

    public var containsOnlyDiskImage: Bool {
        resources.allSatisfy { $0.kind == .diskImage }
    }

    public func count(of kind: DockerResourceKind) -> Int {
        resources.filter { $0.kind == kind }.count
    }
}

public struct DockerScan: Sendable, Equatable {
    public let available: Bool
    public let resources: [DockerResource]
    public let error: String?

    public init(available: Bool, resources: [DockerResource], error: String?) {
        self.available = available
        self.resources = resources
        self.error = error
    }

    public var bytes: Int64 {
        resources.reduce(0) { $0 + $1.bytes }
    }

    public var runningCount: Int {
        resources.filter { $0.isRunning }.count
    }

    public func resources(for kind: DockerResourceKind) -> [DockerResource] {
        resources.filter { $0.kind == kind }
    }

    /// Groups everything by its Compose project so the view can show what each
    /// project owns. Build cache has no project and lands in its own group.
    public var projects: [DockerProject] {
        let grouped = Dictionary(grouping: resources) { $0.projectName }

        return grouped
            .map { DockerProject(name: $0.key, resources: $0.value) }
            .sorted { lhs, rhs in
                if lhs.containsOnlyBuildCache != rhs.containsOnlyBuildCache {
                    return !lhs.containsOnlyBuildCache
                }

                if lhs.runningCount != rhs.runningCount {
                    return lhs.runningCount > rhs.runningCount
                }

                if lhs.bytes != rhs.bytes {
                    return lhs.bytes > rhs.bytes
                }

                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
    }
}

/// Reads the real Docker inventory through the CLI, so the cleanup view can
/// show images, containers, volumes and build cache grouped by project. It only
/// removes resources that the user selects.
public struct DockerScanner: Sendable {
    public init() {}

    public func scan() -> DockerScan {
        let info = Self.run(["info", "--format", "{{json .ServerVersion}}"])

        guard info.status == 0 else {
            let message = info.stderr.trimmingCharacters(in: .whitespacesAndNewlines)

            return DockerScan(
                available: false,
                resources: [Self.diskImageResource()].compactMap { $0 },
                error: message.isEmpty ? "Docker is not running." : message
            )
        }

        let summary = Self.run(["system", "df", "-v", "--format", "{{json .}}"])

        guard summary.status == 0 else {
            let message = summary.stderr.trimmingCharacters(in: .whitespacesAndNewlines)

            return DockerScan(
                available: false,
                resources: [],
                error: message.isEmpty ? "Docker could not report its disk usage." : message
            )
        }

        let imageIDs = Self.run(["image", "ls", "-q"])
            .stdout
            .split(separator: "\n")
            .map(String.init)

        var projects: [String: String] = [:]
        var services: [String: String] = [:]

        if !imageIDs.isEmpty {
            let inspect = Self.run(
                ["image", "inspect"]
                    + imageIDs
                    + ["--format", "{{.Id}}|{{index .Config.Labels \"com.docker.compose.project\"}}|{{index .Config.Labels \"com.docker.compose.service\"}}"],
                timeout: 60
            )

            let maps = Self.imageInspectMap(from: inspect.stdout)
            projects = maps.projects
            services = maps.services
        }

        let resources = Self.resources(
            fromSystemDF: summary.stdout,
            imageProjects: projects,
            imageServices: services
        )
        .sorted { $0.bytes > $1.bytes }

        return DockerScan(available: true, resources: resources, error: nil)
    }

    public func clean(
        _ resources: [DockerResource],
        progress: (@Sendable (Double) -> Void)? = nil
    ) -> CleanupResult {
        let total = max(resources.reduce(0) { $0 + $1.bytes }, 1)
        var removedBytes: Int64 = 0
        var removedCount = 0
        var failedCount = 0
        var prunedBuildCache = false

        for resource in resources {
            if resource.kind == .diskImage {
                let url = URL(fileURLWithPath: resource.id)

                if Self.isDockerDiskImage(url),
                   (try? FileManager.default.removeItem(at: url)) != nil {
                    removedBytes += resource.bytes
                    removedCount += 1
                } else {
                    failedCount += 1
                }

                progress?(min(1, Double(removedBytes) / Double(total)))
                continue
            }

            let result: CommandResult

            switch resource.kind {
            case .image:
                result = Self.run(["image", "rm", resource.id])
            case .container:
                result = Self.run(["rm", resource.id])
            case .volume:
                result = Self.run(["volume", "rm", resource.id])
            case .buildCache:
                if prunedBuildCache {
                    continue
                }

                prunedBuildCache = true
                result = Self.run(["builder", "prune", "-f"])
            case .diskImage:
                continue
            }

            if result.status == 0 {
                removedBytes += resource.bytes
                removedCount += 1
            } else {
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

    // MARK: - Parsing

    public static func bytes(from size: String) -> Int64 {
        let value = size
            .replacingOccurrences(of: ",", with: "")
            .uppercased()
            .trimmingCharacters(in: .whitespaces)

        guard let first = value.split(separator: " ").first else {
            return 0
        }

        let units: [(String, Double)] = [
            ("TB", 1_000_000_000_000),
            ("GB", 1_000_000_000),
            ("MB", 1_000_000),
            ("KB", 1_000),
            ("B", 1),
        ]

        for (suffix, multiplier) in units {
            if first.hasSuffix(suffix),
               let number = Double(first.dropLast(suffix.count)) {
                return Int64(number * multiplier)
            }
        }

        return 0
    }

    /// `docker system df -v` reports images, containers, volumes and build
    /// cache in one document, including the Compose labels on containers and
    /// volumes. Images carry no labels there, so their project comes from the
    /// image inspect map when one is supplied.
    public static func resources(
        fromSystemDF output: String,
        imageProjects: [String: String] = [:],
        imageServices: [String: String] = [:]
    ) -> [DockerResource] {
        guard let data = output.data(using: .utf8),
              let document = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        let images = (document["Images"] as? [[String: Any]] ?? [])
            .compactMap { imageResource(from: $0, projects: imageProjects, services: imageServices) }
        let containers = (document["Containers"] as? [[String: Any]] ?? [])
            .compactMap(containerResource(from:))
        let volumes = (document["Volumes"] as? [[String: Any]] ?? [])
            .compactMap(volumeResource(from:))
        let cache = buildCacheResources(from: document["BuildCache"] as? [[String: Any]] ?? [])

        return images + containers + volumes + cache
    }

    public static func imageResources(
        from jsonLines: [String],
        projects: [String: String] = [:],
        services: [String: String] = [:]
    ) -> [DockerResource] {
        jsonLines.compactMap { line in
            guard let object = json(line) else {
                return nil
            }

            return imageResource(from: object, projects: projects, services: services)
        }
    }

    public static func containerResources(from jsonLines: [String]) -> [DockerResource] {
        jsonLines.compactMap { line in
            guard let object = json(line) else {
                return nil
            }

            return containerResource(from: object)
        }
    }

    public static func volumeResources(from jsonLines: [String]) -> [DockerResource] {
        jsonLines.compactMap { line in
            guard let object = json(line) else {
                return nil
            }

            return volumeResource(from: object)
        }
    }

    public static func summaryResources(from jsonLines: [String]) -> [DockerResource] {
        let objects = jsonLines
            .compactMap(json)
            .filter { object in
                guard let type = object["Type"] as? String else {
                    return true
                }

                return type.lowercased().contains("build")
            }

        return buildCacheResources(from: objects)
    }

    public static func inspectProjects(from output: String) -> [String: String] {
        inspectLabels(from: output, project: true)
    }

    public static func inspectServices(from output: String) -> [String: String] {
        inspectLabels(from: output, project: false)
    }

    /// Parses the `docker image inspect` format `id|project|service` lines.
    public static func imageInspectMap(from output: String) -> (
        projects: [String: String],
        services: [String: String]
    ) {
        var projects: [String: String] = [:]
        var services: [String: String] = [:]

        for line in output.split(separator: "\n").map(String.init) {
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)

            guard parts.count >= 3 else {
                continue
            }

            let id = parts[0]
            let project = clean(parts[1])
            let service = clean(parts[2])

            if let project {
                projects[id] = project
            }

            if let service {
                services[id] = service
            }
        }

        return (projects, services)
    }

    private static func inspectLabels(from output: String, project: Bool) -> [String: String] {
        let map = imageInspectMap(from: output)

        return project ? map.projects : map.services
    }

    private static func imageResource(
        from object: [String: Any],
        projects: [String: String],
        services: [String: String]
    ) -> DockerResource? {
        let id = object["ID"] as? String ?? ""

        guard !id.isEmpty else {
            return nil
        }

        let repository = object["Repository"] as? String ?? "<none>"
        let tag = object["Tag"] as? String ?? "<none>"
        let created = object["CreatedSince"] as? String ?? ""
        let dangling = repository == "<none>" || repository.isEmpty
        let project = projects[id] ?? projects[shortID(id)]
        let service = services[id] ?? services[shortID(id)]

        return DockerResource(
            id: id,
            title: dangling ? shortID(id) : "\(repository):\(tag)",
            subtitle: dangling
                ? "Dangling image · \(created.isEmpty ? "created recently" : created)"
                : "\(created.isEmpty ? "Image" : created)",
            bytes: bytes(from: object["Size"] as? String ?? "0B"),
            kind: .image,
            isDangling: dangling,
            project: project,
            service: service
        )
    }

    private static func containerResource(from object: [String: Any]) -> DockerResource? {
        let id = object["ID"] as? String ?? ""

        guard !id.isEmpty else {
            return nil
        }

        let names = object["Names"] as? String ?? ""
        let image = object["Image"] as? String ?? ""
        let state = object["State"] as? String ?? ""
        let status = object["Status"] as? String ?? ""
        let running = state.lowercased() == "running"
        let labels = labels(from: object["Labels"] as? String)
        let project = labels["com.docker.compose.project"]
        let service = labels["com.docker.compose.service"]
        let descriptor = [service, image]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")

        return DockerResource(
            id: shortID(id),
            title: names.isEmpty ? shortID(id) : names,
            subtitle: "\(descriptor.isEmpty ? "Container" : descriptor) · \(status.isEmpty ? state : status)",
            bytes: bytes(from: object["Size"] as? String ?? "0B"),
            kind: .container,
            isRunning: running,
            project: project,
            service: service
        )
    }

    private static func volumeResource(from object: [String: Any]) -> DockerResource? {
        let name = object["Name"] as? String ?? ""

        guard !name.isEmpty else {
            return nil
        }

        let driver = object["Driver"] as? String ?? "local"
        let size = object["Size"] as? String
        let labels = labels(from: object["Labels"] as? String)
        let project = labels["com.docker.compose.project"]
        let links = object["Links"] as? String ?? "0"
        let detail = "Volume · \(driver) · \(links) container\(links == "1" ? "" : "s")"

        return DockerResource(
            id: name,
            title: name,
            subtitle: detail,
            bytes: size.map { bytes(from: $0) } ?? 0,
            kind: .volume,
            project: project
        )
    }

    private static func buildCacheResources(from objects: [[String: Any]]) -> [DockerResource] {
        let reclaimable = objects.filter { ($0["InUse"] as? String)?.lowercased() != "true" }
        let bytes = reclaimable.reduce(Int64(0)) { total, object in
            total + self.bytes(from: object["Size"] as? String ?? "0B")
        }
        let inUse = objects.count - reclaimable.count

        guard !objects.isEmpty else {
            return []
        }

        return [
            DockerResource(
                id: "docker-build-cache",
                title: "Build cache",
                subtitle: "\(reclaimable.count) reclaimable record\(reclaimable.count == 1 ? "" : "s") · \(inUse) in use",
                bytes: bytes,
                kind: .buildCache
            ),
        ]
    }

    private static func labels(from value: String?) -> [String: String] {
        guard let value, !value.isEmpty else {
            return [:]
        }

        var labels: [String: String] = [:]

        for pair in value.split(separator: ",") {
            let parts = pair.split(separator: "=", maxSplits: 1)

            if parts.count == 2 {
                labels[String(parts[0])] = String(parts[1])
            }
        }

        return labels
    }

    private static func clean(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)

        guard !trimmed.isEmpty, trimmed != "<no value>", trimmed != "<none>" else {
            return nil
        }

        return trimmed
    }

    private static func shortID(_ id: String) -> String {
        String(id.replacingOccurrences(of: "sha256:", with: "").prefix(12)).lowercased()
    }

    private static func json(_ line: String) -> [String: Any]? {
        guard let data = line.data(using: .utf8) else {
            return nil
        }

        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    // MARK: - Process

    private struct CommandResult {
        let status: Int32
        let stdout: String
        let stderr: String
    }

    private static func dockerPath() -> String {
        let candidates = [
            "/usr/local/bin/docker",
            "/opt/homebrew/bin/docker",
            "/usr/bin/docker",
            "/Applications/Docker.app/Contents/Resources/bin/docker",
        ]

        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }

        return "/usr/bin/env"
    }

    private static func diskImageResource() -> DockerResource? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [
            home.appendingPathComponent("Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"),
            home.appendingPathComponent("Library/Containers/com.docker.docker/Data/vms/0/Docker.raw"),
            home.appendingPathComponent("Library/Containers/com.docker.docker/Data/Docker.raw"),
        ]

        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            let values = try? url.resourceValues(
                forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey]
            )
            let bytes = Int64(values?.totalFileAllocatedSize ?? values?.fileSize ?? 0)

            guard bytes > 0 else {
                continue
            }

            return DockerResource(
                id: url.path,
                title: "Docker.raw",
                subtitle: "Docker Desktop is not running. Removing this deletes every image, container and volume.",
                bytes: bytes,
                kind: .diskImage
            )
        }

        return nil
    }

    private static func isDockerDiskImage(_ url: URL) -> Bool {
        url.lastPathComponent == "Docker.raw"
            && url.path.contains("/Library/Containers/com.docker.docker/Data/")
    }

    private static func run(_ arguments: [String], timeout: TimeInterval = 45) -> CommandResult {
        let process = Process()
        let docker = dockerPath()

        if docker == "/usr/bin/env" {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["docker"] + arguments
        } else {
            process.executableURL = URL(fileURLWithPath: docker)
            process.arguments = arguments
        }

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        do {
            try process.run()
        } catch {
            return CommandResult(status: 127, stdout: "", stderr: "\(error)")
        }

        let watchdog = DispatchWorkItem {
            if process.isRunning {
                process.terminate()
                kill(process.processIdentifier, SIGKILL)
            }
        }

        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)

        // Read both pipes while the child runs. Waiting first deadlocks as soon
        // as Docker writes more than one pipe buffer, which `system df -v` does
        // on a real machine.
        let group = DispatchGroup()
        let outBox = DockerDataBox()
        let errBox = DockerDataBox()

        group.enter()
        DispatchQueue.global().async {
            outBox.data = stdout.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        group.enter()
        DispatchQueue.global().async {
            errBox.data = stderr.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        process.waitUntilExit()
        watchdog.cancel()
        _ = group.wait(timeout: .now() + 10)

        let output = String(data: outBox.data, encoding: .utf8) ?? ""
        let error = String(data: errBox.data, encoding: .utf8) ?? ""

        return CommandResult(
            status: process.terminationStatus,
            stdout: output,
            stderr: error
        )
    }
}
