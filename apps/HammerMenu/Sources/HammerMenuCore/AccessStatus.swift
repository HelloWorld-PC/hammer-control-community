import Foundation

/// Reports whether macOS privacy controls are blocking the folders Utilities
/// needs. Files and Folders covers Desktop, Documents and Downloads; Full Disk
/// Access is only needed for the deepest cleanup and uninstaller leftovers.
public struct AccessStatus: Sendable, Equatable {
    public let fullDiskAccess: Bool
    public let blockedFolders: [String]

    public init(fullDiskAccess: Bool, blockedFolders: [String]) {
        self.fullDiskAccess = fullDiskAccess
        self.blockedFolders = blockedFolders
    }

    public var needsAttention: Bool {
        !blockedFolders.isEmpty
    }

    public static func current(
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> AccessStatus {
        let manager = FileManager.default
        let folders: [(String, URL)] = [
            ("Desktop", home.appendingPathComponent("Desktop")),
            ("Documents", home.appendingPathComponent("Documents")),
            ("Downloads", home.appendingPathComponent("Downloads")),
        ]

        var blocked: [String] = []

        for (name, url) in folders {
            guard manager.fileExists(atPath: url.path) else {
                continue
            }

            do {
                _ = try manager.contentsOfDirectory(
                    at: url,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                )
            } catch {
                let code = (error as NSError).code

                if code == 257 || code == 1 {
                    blocked.append(name)
                }
            }
        }

        let tcc = home.appendingPathComponent(
            "Library/Application Support/com.apple.TCC/TCC.db"
        )
        let fullDiskAccess = canReadFirstByte(at: tcc)

        return AccessStatus(fullDiskAccess: fullDiskAccess, blockedFolders: blocked)
    }

    private static func canReadFirstByte(at url: URL) -> Bool {
        guard let handle = FileHandle(forReadingAtPath: url.path) else {
            return false
        }

        defer { try? handle.close() }

        return (try? handle.read(upToCount: 1)) != nil
    }
}
