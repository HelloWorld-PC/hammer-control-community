import Foundation
import HammerMenuCore

struct ReleaseInfo: Identifiable, Sendable {
    let version: String
    let url: URL
    let pkgURL: URL?
    let sha256: String?
    let minMacOS: String?
    let channel: String
    let notes: String
    let publishedAt: String?

    var id: String { version }

    var isNewer: Bool {
        VersionComparator.compare(version, Brand.version) == .orderedDescending
    }
}

enum UpdateChecker {
    static var manifestURL: URL {
        #if DEBUG
            if let raw = ProcessInfo.processInfo.environment["HAMMER_UPDATE_MANIFEST_URL"],
               let url = URL(string: raw)
            {
                return url
            }
        #endif

        return URL(
            string: "https://github.com/HelloWorld-PC/patch-engine/releases/latest/download/HammerControl-latest.json"
        )!
    }

    static func latest() async throws -> ReleaseInfo {
        if let release = try? await manifest() {
            return release
        }

        return try await githubRelease()
    }

    private static func manifest() async throws -> ReleaseInfo {
        var request = URLRequest(url: manifestURL)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("HammerControl/\(Brand.version)", forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw UpdateCheckError(message: "The update manifest is unavailable.")
        }

        guard data.count <= 1_000_000 else {
            throw UpdateCheckError(message: "The update manifest is too large.")
        }

        let signatureURL = manifestURL.appendingPathExtension("sig")
        var signatureRequest = URLRequest(url: signatureURL)
        signatureRequest.setValue("text/plain", forHTTPHeaderField: "Accept")
        signatureRequest.cachePolicy = .reloadIgnoringLocalCacheData

        let (signatureData, signatureResponse) = try await URLSession.shared.data(
            for: signatureRequest
        )

        guard let signatureHTTP = signatureResponse as? HTTPURLResponse,
              signatureHTTP.statusCode == 200,
              signatureData.count <= 256,
              let signature = String(data: signatureData, encoding: .utf8),
              UpdateManifestPolicy.verifyManifest(data, signatureHex: signature)
        else {
            throw UpdateCheckError(message: "The update manifest signature is not valid.")
        }

        try await verifyPostQuantumManifest(data)

        struct Payload: Decodable {
            let version: String
            let minMacOS: String?
            let channel: String?
            let pkgURL: String?
            let pkgSHA256: String?
            let releaseURL: String?
            let notes: String?
            let publishedAt: String?
            let edition: String?

            enum CodingKeys: String, CodingKey {
                case version
                case minMacOS = "min_macos"
                case channel
                case pkgURL = "pkg_url"
                case pkgSHA256 = "pkg_sha256"
                case releaseURL = "release_url"
                case notes
                case publishedAt = "published_at"
                case edition
            }
        }

        let payload = try JSONDecoder().decode(Payload.self, from: data)

        guard UpdateManifestPolicy.validVersion(payload.version) else {
            throw UpdateCheckError(message: "The update manifest has an invalid version.")
        }

        guard UpdateManifestPolicy.editionMatches(payload.edition, expected: Brand.edition.rawValue) else {
            throw UpdateCheckError(message: "The update manifest is for another edition.")
        }

        if let pkg = payload.pkgURL {
            guard UpdateManifestPolicy.allowedPackageURL(pkg) else {
                throw UpdateCheckError(message: "The update package host is not allowed.")
            }
        }

        if let sha = payload.pkgSHA256 {
            guard UpdateManifestPolicy.validSHA256(sha) else {
                throw UpdateCheckError(message: "The update checksum is invalid.")
            }
        }
        let releaseURL = URL(string: payload.releaseURL ?? "")
            ?? URL(string: "https://github.com/HelloWorld-PC/patch-engine/releases")!

        return ReleaseInfo(
            version: payload.version,
            url: releaseURL,
            pkgURL: payload.pkgURL.flatMap(URL.init(string:)),
            sha256: payload.pkgSHA256,
            minMacOS: payload.minMacOS,
            channel: payload.channel ?? "stable",
            notes: payload.notes ?? "Release notes are available on the release page.",
            publishedAt: payload.publishedAt
        )
    }

    /// Verify the ML-DSA signature with the engine binary. The engine embeds the
    /// release PQ public key; CryptoKit does not expose ML-DSA on macOS.
    private static func verifyPostQuantumManifest(_ data: Data) async throws {
        let signatureURL = manifestURL.appendingPathExtension("sig.mldsa")
        var request = URLRequest(url: signatureURL)
        request.setValue("text/plain", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let (signatureData, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              signatureData.count <= 8192,
              let signature = String(data: signatureData, encoding: .utf8)
        else {
            throw UpdateCheckError(message: "The post-quantum manifest signature is unavailable.")
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("hammer-pq-\(UUID().uuidString)", isDirectory: true)

        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw UpdateCheckError(message: "The post-quantum check could not be prepared.")
        }

        let manifestPath = directory.appendingPathComponent("manifest.json")
        let signaturePath = directory.appendingPathComponent("manifest.sig")

        do {
            try data.write(to: manifestPath)
            try signature.write(to: signaturePath, atomically: true, encoding: .utf8)
        } catch {
            throw UpdateCheckError(message: "The post-quantum check could not be prepared.")
        }

        let result = await ProcessRunner.run(
            executable: Config.patchEngineBinary,
            arguments: [
                "pq", "verify",
                "--file", manifestPath.path,
                "--signature", signaturePath.path,
            ],
            timeout: 20
        )

        if case .failure(let error) = result {
            throw UpdateCheckError(message: "The post-quantum manifest signature is not valid. \(error.message)")
        }
    }

    private static func githubRelease() async throws -> ReleaseInfo {
        guard let url = URL(string: "https://api.github.com/repos/HelloWorld-PC/patch-engine/releases/latest") else {
            throw UpdateCheckError(message: "The release URL is invalid.")
        }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("HammerControl/\(Brand.version)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw UpdateCheckError(message: "GitHub returned status \(status).")
        }

        struct Payload: Decodable {
            let tagName: String
            let htmlUrl: String
            let body: String?
            let publishedAt: String?

            enum CodingKeys: String, CodingKey {
                case tagName = "tag_name"
                case htmlUrl = "html_url"
                case body
                case publishedAt = "published_at"
            }
        }

        let payload = try JSONDecoder().decode(Payload.self, from: data)
        let version = payload.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))

        guard let releaseURL = URL(string: payload.htmlUrl) else {
            throw UpdateCheckError(message: "The release link is invalid.")
        }

        return ReleaseInfo(
            version: version,
            url: releaseURL,
            pkgURL: nil,
            sha256: nil,
            minMacOS: nil,
            channel: "stable",
            notes: payload.body ?? "Release notes are available on the release page.",
            publishedAt: payload.publishedAt
        )
    }
}

struct UpdateCheckError: Error, Sendable {
    let message: String
}
