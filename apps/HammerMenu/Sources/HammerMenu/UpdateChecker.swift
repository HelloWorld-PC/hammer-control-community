import Foundation
import HammerMenuCore

struct ReleaseInfo: Identifiable, Sendable {
    let version: String
    let url: URL
    let body: String
    let publishedAt: String?

    var id: String { version }
}

enum UpdateChecker {
    static func latest() async throws -> ReleaseInfo {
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
            let body: String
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
            body: payload.body,
            publishedAt: payload.publishedAt
        )
    }
}

struct UpdateCheckError: Error, Sendable {
    let message: String
}
