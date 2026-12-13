import Foundation

/// Validation for the update manifest and the package metadata it carries.
public enum UpdateManifestPolicy {
    public static let allowedPackageHosts = [
        "github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com",
    ]

    public static func validVersion(_ version: String) -> Bool {
        matches(version, pattern: "^[0-9]{1,4}(\\.[0-9]{1,4}){1,3}$")
    }

    public static func validSHA256(_ value: String) -> Bool {
        matches(value, pattern: "^[0-9a-fA-F]{64}$")
    }

    private static func matches(_ value: String, pattern: String) -> Bool {
        guard let range = value.range(of: pattern, options: .regularExpression) else {
            return false
        }

        return range == value.startIndex..<value.endIndex
    }

    public static func allowedPackageURL(_ value: String) -> Bool {
        guard let url = URL(string: value),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased()
        else {
            return false
        }

        return allowedPackageHosts.contains(host)
    }

    public static func editionMatches(_ edition: String?, expected: String) -> Bool {
        guard let edition, !edition.isEmpty else {
            return true
        }

        return edition.lowercased() == expected.lowercased()
    }

    public static func teamID(fromPkgutilOutput output: String) -> String? {
        for line in output.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            guard trimmed.contains("Developer ID Installer:") else {
                continue
            }

            guard let open = trimmed.lastIndex(of: "("),
                  let close = trimmed.lastIndex(of: ")"),
                  open < close
            else {
                continue
            }

            let identifier = trimmed[trimmed.index(after: open)..<close]

            if identifier.count == 10,
               identifier.allSatisfy({ $0.isNumber || ($0.isLetter && $0.isUppercase) })
            {
                return String(identifier)
            }
        }

        return nil
    }
}
