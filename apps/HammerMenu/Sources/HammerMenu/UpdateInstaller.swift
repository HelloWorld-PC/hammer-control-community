import CryptoKit
import Foundation
import HammerMenuCore

enum UpdateInstaller {
    static func prepare(_ release: ReleaseInfo) async throws -> URL {
        guard let pkgURL = release.pkgURL, let expected = release.sha256 else {
            throw UpdateInstallError(
                message: "This release does not publish a verifiable installer. Open the release page instead."
            )
        }

        guard UpdateManifestPolicy.allowedPackageURL(pkgURL.absoluteString) else {
            throw UpdateInstallError(message: "The installer host is not allowed.")
        }

        guard UpdateManifestPolicy.validVersion(release.version) else {
            throw UpdateInstallError(message: "The release version is invalid.")
        }

        guard UpdateManifestPolicy.validSHA256(expected) else {
            throw UpdateInstallError(message: "The release checksum is invalid.")
        }

        if let minimum = release.minMacOS, !supports(minimum) {
            throw UpdateInstallError(
                message: "Hammer Control \(release.version) requires macOS \(minimum) or newer."
            )
        }

        let (temporary, response) = try await URLSession.shared.download(from: pkgURL)

        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw UpdateInstallError(message: "The installer download failed.")
        }

        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/hammer-control/updates", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let destination = directory.appendingPathComponent("HammerControl-\(release.version).pkg")

        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }

        try FileManager.default.moveItem(at: temporary, to: destination)

        let data = try Data(contentsOf: destination, options: .mappedIfSafe)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()

        guard digest.caseInsensitiveCompare(expected) == .orderedSame else {
            try? FileManager.default.removeItem(at: destination)
            throw UpdateInstallError(message: "The installer checksum does not match the release manifest.")
        }

        let signature = await ProcessRunner.run(
            executable: "/usr/sbin/pkgutil",
            arguments: ["--check-signature", destination.path],
            timeout: 30
        )

        switch signature {
        case .failure(let error):
            throw UpdateInstallError(message: "The installer signature is not valid. \(error.message)")
        case .success(let output):
            guard UpdateManifestPolicy.teamID(fromPkgutilOutput: output.stdout) == "PU4229499S" else {
                throw UpdateInstallError(
                    message: "The installer was not signed by the Hammer Control team."
                )
            }
        }

        let assessment = await ProcessRunner.run(
            executable: "/usr/sbin/spctl",
            arguments: ["--assess", "--type", "install", "-vv", destination.path],
            timeout: 30
        )

        if case .failure(let error) = assessment {
            throw UpdateInstallError(message: "macOS did not accept the installer. \(error.message)")
        }

        guard let packageVersion = await packageVersion(at: destination) else {
            throw UpdateInstallError(message: "The installer version could not be verified.")
        }

        guard packageVersion == release.version else {
            throw UpdateInstallError(
                message: "The installer version does not match the update manifest."
            )
        }

        return destination
    }

    /// Expand the signed package and read its own version. This stops a signed
    /// manifest from pointing at an older package with a newer version label.
    static func packageVersion(at url: URL) async -> String? {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("hammer-update-\(UUID().uuidString)", isDirectory: true)
        let expanded = directory.appendingPathComponent("expanded", isDirectory: true)

        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        do {
            try FileManager.default.createDirectory(
                at: expanded,
                withIntermediateDirectories: true
            )
        } catch {
            return nil
        }

        let result = await ProcessRunner.run(
            executable: "/usr/sbin/pkgutil",
            arguments: ["--expand", url.path, expanded.path],
            timeout: 120
        )

        guard case .success = result else {
            return nil
        }

        let info = expanded.appendingPathComponent("PackageInfo")

        if let xml = try? String(contentsOf: info, encoding: .utf8) {
            return UpdateManifestPolicy.packageVersion(fromPackageInfo: xml)
        }

        let distribution = expanded.appendingPathComponent("Distribution")

        if let xml = try? String(contentsOf: distribution, encoding: .utf8),
           let version = UpdateManifestPolicy.packageVersion(fromDistribution: xml) {
            return version
        }

        // A product archive keeps the component package in a nested .pkg.
        if let children = try? FileManager.default.contentsOfDirectory(
            at: expanded,
            includingPropertiesForKeys: nil
        ),
            let component = children.first(where: { $0.pathExtension == "pkg" }),
            let xml = try? String(
                contentsOf: component.appendingPathComponent("PackageInfo"),
                encoding: .utf8
            ) {
            return UpdateManifestPolicy.packageVersion(fromPackageInfo: xml)
        }

        return nil
    }

    private static func supports(_ minimum: String) -> Bool {
        let required = minimum.split(separator: ".").compactMap { Int($0) }
        let current = ProcessInfo.processInfo.operatingSystemVersion

        guard !required.isEmpty else {
            return true
        }

        let values = [current.majorVersion, current.minorVersion, current.patchVersion]

        for index in 0..<max(required.count, values.count) {
            let a = index < required.count ? required[index] : 0
            let b = index < values.count ? values[index] : 0

            if b < a {
                return false
            }

            if b > a {
                return true
            }
        }

        return true
    }
}

struct UpdateInstallError: Error, LocalizedError, Sendable {
    let message: String

    var errorDescription: String? {
        message
    }
}
