import Foundation

public enum LargeFileKind: String, Sendable, CaseIterable {
    case video
    case archive
    case diskImage
    case document
    case other

    public var title: String {
        switch self {
        case .video:
            return "Video"
        case .archive:
            return "Archive"
        case .diskImage:
            return "Disk image"
        case .document:
            return "Document"
        case .other:
            return "Other"
        }
    }

    public var systemImage: String {
        switch self {
        case .video:
            return "film"
        case .archive:
            return "doc.zipper"
        case .diskImage:
            return "externaldrive"
        case .document:
            return "doc.text"
        case .other:
            return "doc"
        }
    }
}

public struct LargeFile: Identifiable, Sendable, Equatable {
    public let id: String
    public let url: URL
    public let bytes: Int64
    public let modifiedAt: Date?
    public let kind: LargeFileKind

    public init(id: String, url: URL, bytes: Int64, modifiedAt: Date?, kind: LargeFileKind) {
        self.id = id
        self.url = url
        self.bytes = bytes
        self.modifiedAt = modifiedAt
        self.kind = kind
    }

    public var name: String {
        url.lastPathComponent
    }

    public var directory: String {
        url.deletingLastPathComponent().path.replacingOccurrences(
            of: FileManager.default.homeDirectoryForCurrentUser.path,
            with: "~"
        )
    }
}

public struct LargeFileScan: Sendable, Equatable {
    public let minimumBytes: Int64
    public let files: [LargeFile]

    public init(minimumBytes: Int64, files: [LargeFile]) {
        self.minimumBytes = minimumBytes
        self.files = files
    }

    public var bytes: Int64 {
        files.reduce(0) { $0 + $1.bytes }
    }

    public func bytes(for kind: LargeFileKind) -> Int64 {
        files.filter { $0.kind == kind }.reduce(0) { $0 + $1.bytes }
    }
}

/// Finds the biggest files in the home folder, outside the folders that disk
/// cleanup already owns. It never descends into Library, Applications, Trash,
/// hidden folders or package bundles.
public struct LargeFileScanner: Sendable {
    public static let thresholds: [Int64] = [
        512 * 1024 * 1024,
        1024 * 1024 * 1024,
        2 * 1024 * 1024 * 1024,
        5 * 1024 * 1024 * 1024,
    ]

    /// The picker labels use the exact binary sizes, not the decimal
    /// ByteCountFormatter output, so 1 GB reads as 1 GB and not 1.07 GB.
    public static func thresholdLabel(_ bytes: Int64) -> String {
        switch bytes {
        case 512 * 1024 * 1024:
            return "512 MB"
        case 1024 * 1024 * 1024:
            return "1 GB"
        case 2 * 1024 * 1024 * 1024:
            return "2 GB"
        case 5 * 1024 * 1024 * 1024:
            return "5 GB"
        default:
            return Format.bytes(bytes)
        }
    }

    private let home: URL

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home.standardizedFileURL
    }

    public func scan(minimumBytes: Int64) -> LargeFileScan {
        let keys: [URLResourceKey] = [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .fileSizeKey,
            .contentModificationDateKey,
        ]

        guard let enumerator = FileManager.default.enumerator(
            at: home,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in true }
        ) else {
            return LargeFileScan(minimumBytes: minimumBytes, files: [])
        }

        var files: [LargeFile] = []

        for case let url as URL in enumerator {
            if shouldSkip(url) {
                enumerator.skipDescendants()
                continue
            }

            guard let values = try? url.resourceValues(forKeys: Set(keys)) else {
                continue
            }

            guard values.isSymbolicLink != true, values.isRegularFile == true else {
                continue
            }

            let bytes = Int64(values.fileSize ?? 0)

            guard bytes >= minimumBytes else {
                continue
            }

            files.append(
                LargeFile(
                    id: url.path,
                    url: url,
                    bytes: bytes,
                    modifiedAt: values.contentModificationDate,
                    kind: kind(for: url)
                )
            )
        }

        return LargeFileScan(
            minimumBytes: minimumBytes,
            files: files.sorted { $0.bytes > $1.bytes }
        )
    }

    public func remove(
        _ files: [LargeFile],
        progress: (@Sendable (Double) -> Void)? = nil
    ) -> CleanupResult {
        let manager = FileManager.default
        let total = max(files.reduce(0) { $0 + $1.bytes }, 1)
        var removedBytes: Int64 = 0
        var removedCount = 0
        var failedCount = 0

        for file in files {
            let url = file.url.standardizedFileURL

            guard isInsideHome(url) else {
                failedCount += 1
                continue
            }

            do {
                try manager.removeItem(at: url)
                removedBytes += file.bytes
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

    private func shouldSkip(_ url: URL) -> Bool {
        let homePath = home.resolvingSymlinksInPath().standardizedFileURL.path
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path

        guard path != homePath, path.hasPrefix(homePath + "/") else {
            return false
        }

        let relative = String(path.dropFirst(homePath.count + 1))
        let first = relative.split(separator: "/").first.map(String.init) ?? ""

        return ["Library", "Applications", ".Trash"].contains(first)
    }

    private func kind(for url: URL) -> LargeFileKind {
        switch url.pathExtension.lowercased() {
        case "mp4", "mov", "mkv", "avi", "m4v", "wmv", "flv", "webm":
            return .video
        case "zip", "tar", "gz", "bz2", "xz", "7z", "rar", "tgz":
            return .archive
        case "dmg", "iso", "img", "sparseimage", "sparsebundle":
            return .diskImage
        case "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "key", "pages", "numbers":
            return .document
        default:
            return .other
        }
    }

    private func isInsideHome(_ url: URL) -> Bool {
        let homePath = home.resolvingSymlinksInPath().standardizedFileURL.path
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path

        return path != homePath && path.hasPrefix(homePath + "/")
    }
}
