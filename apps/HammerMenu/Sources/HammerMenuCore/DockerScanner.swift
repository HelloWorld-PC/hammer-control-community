import Foundation

public enum DockerResourceKind: String, Sendable, CaseIterable {
    case image
    case container
    case volume
    case buildCache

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

    public init(
        id: String,
        title: String,
        subtitle: String,
        bytes: Int64,
        kind: DockerResourceKind,
        isRunning: Bool = false,
        isDangling: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.bytes = bytes
        self.kind = kind
        self.isRunning = isRunning
        self.isDangling = isDangling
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

    public func resources(for kind: DockerResourceKind) -> [DockerResource] {
        resources.filter { $0.kind == kind }
    }
}

/// Reads the real Docker inventory through the CLI, so the cleanup view can
/// show images, containers, volumes and build cache instead of one opaque
/// Docker.raw file. It only removes resources that the user selects.
public struct DockerScanner: Sendable {
    public init() {}

    public func scan() -> DockerScan {
        let info = Self.run(["info", "--format", "{{json .ServerVersion}}"])

        guard info.status == 0 else {
            let message = info.stderr.trimmingCharacters(in: .whitespacesAndNewlines)

            return DockerScan(
                available: false,
                resources: [],
                error: message.isEmpty ? "Docker is not running." : message
            )
        }

        let summary = Self.run(["system", "df", "--format", "{{json .}}"])
        let images = Self.run(["image", "ls", "--format", "{{json .}}"])
        let containers = Self.run(["ps", "-a", "--format", "{{json .}}"])
        let volumes = Self.run(["volume", "ls", "--format", "{{json .}}"])

        let resources = Self.imageResources(from: Self.lines(images.stdout))
            + Self.containerResources(from: Self.lines(containers.stdout))
            + Self.volumeResources(from: Self.lines(volumes.stdout))
            + Self.summaryResources(from: Self.lines(summary.stdout))

        return DockerScan(
            available: true,
            resources: resources.sorted { $0.bytes > $1.bytes },
            error: nil
        )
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
            let result: CommandResult

            switch resource.kind {
            case .image:
                result = Self.run(["image", "rm", resource.id])
            case .container:
                result = Self.run(["rm", resource.id])
            case .volume:
                result = Self.run(["volume", "rm", resource.title])
            case .buildCache:
                if prunedBuildCache {
                    continue
                }

                prunedBuildCache = true
                result = Self.run(["builder", "prune", "-f"])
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
        let first = size.split(separator: " ").first.map(String.init) ?? size
        let value = first.replacingOccurrences(of: ",", with: "").uppercased()

        let units: [(String, Double)] = [
            ("TB", 1_000_000_000_000),
            ("GB", 1_000_000_000),
            ("MB", 1_000_000),
            ("KB", 1_000),
            ("B", 1),
        ]

        for (suffix, multiplier) in units {
            if value.hasSuffix(suffix),
               let number = Double(value.dropLast(suffix.count)) {
                return Int64(number * multiplier)
            }
        }

        return 0
    }

    public static func imageResources(from jsonLines: [String]) -> [DockerResource] {
        jsonLines.compactMap { line in
            guard let object = json(line) else {
                return nil
            }

            let id = object["ID"] as? String ?? ""
            let repository = object["Repository"] as? String ?? "<none>"
            let tag = object["Tag"] as? String ?? "<none>"
            let created = object["CreatedSince"] as? String ?? ""
            let dangling = repository == "<none>"

            return DockerResource(
                id: id,
                title: dangling ? (id.isEmpty ? "Dangling image" : id) : "\(repository):\(tag)",
                subtitle: "Image · \(created.isEmpty ? "created recently" : created)",
                bytes: bytes(from: object["Size"] as? String ?? "0B"),
                kind: .image,
                isDangling: dangling
            )
        }
    }

    public static func containerResources(from jsonLines: [String]) -> [DockerResource] {
        jsonLines.compactMap { line in
            guard let object = json(line) else {
                return nil
            }

            let id = object["ID"] as? String ?? ""
            let names = object["Names"] as? String ?? id
            let image = object["Image"] as? String ?? ""
            let state = object["State"] as? String ?? ""
            let status = object["Status"] as? String ?? ""
            let running = state.lowercased() == "running"

            return DockerResource(
                id: id,
                title: names.isEmpty ? id : names,
                subtitle: "Container · \(image) · \(status)",
                bytes: bytes(from: object["Size"] as? String ?? "0B"),
                kind: .container,
                isRunning: running
            )
        }
    }

    public static func volumeResources(from jsonLines: [String]) -> [DockerResource] {
        jsonLines.compactMap { line in
            guard let object = json(line) else {
                return nil
            }

            let name = object["Name"] as? String ?? ""
            let driver = object["Driver"] as? String ?? "local"
            let size = object["Size"] as? String

            return DockerResource(
                id: name,
                title: name,
                subtitle: "Volume · \(driver)\(size == nil ? " · size unavailable" : "")",
                bytes: size.map { bytes(from: $0) } ?? 0,
                kind: .volume
            )
        }
    }

    public static func summaryResources(from jsonLines: [String]) -> [DockerResource] {
        jsonLines.compactMap { line in
            guard let object = json(line) else {
                return nil
            }

            let type = (object["Type"] as? String ?? "").lowercased()

            guard type.contains("build") else {
                return nil
            }

            let reclaimable = object["Reclaimable"] as? String
                ?? object["Size"] as? String
                ?? "0B"

            return DockerResource(
                id: "docker-build-cache",
                title: "Build cache",
                subtitle: "Reclaimable build layers",
                bytes: bytes(from: reclaimable),
                kind: .buildCache
            )
        }
    }

    // MARK: - Process

    private struct CommandResult {
        let status: Int32
        let stdout: String
        let stderr: String
    }

    private static func lines(_ output: String) -> [String] {
        output.split(separator: "\n")
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    private static func json(_ line: String) -> [String: Any]? {
        guard let data = line.data(using: .utf8) else {
            return nil
        }

        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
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

        let kill = DispatchWorkItem {
            if process.isRunning {
                process.terminate()
            }
        }

        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: kill)
        process.waitUntilExit()
        kill.cancel()

        let output = String(
            data: stdout.fileHandleForReading.readDataToEndOfFile(),
            encoding: .utf8
        ) ?? ""
        let error = String(
            data: stderr.fileHandleForReading.readDataToEndOfFile(),
            encoding: .utf8
        ) ?? ""

        return CommandResult(
            status: process.terminationStatus,
            stdout: output,
            stderr: error
        )
    }
}
