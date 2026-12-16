import CryptoKit
import Foundation

/// Validation for the update manifest and the package metadata it carries.
public enum UpdateManifestPolicy {
    /// Public half of the dedicated update-manifest signing key. The private
    /// half lives in the release secret store, never in this repository.
    public static let updateManifestPublicKeyBase64 = "UpLwfoY41g4DJZHc03Rk/Ho2DzIlfGWTYktganMUSEg="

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

    public static func verifyManifest(
        _ data: Data,
        signatureHex: String,
        publicKeyBase64: String = updateManifestPublicKeyBase64
    ) -> Bool {
        let trimmed = signatureHex.trimmingCharacters(in: .whitespacesAndNewlines)

        guard trimmed.count == 128,
              let signature = hexData(trimmed),
              let keyData = Data(base64Encoded: publicKeyBase64),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData)
        else {
            return false
        }

        return key.isValidSignature(signature, for: data)
    }

    /// Read the version attribute from an expanded package's PackageInfo.
    public static func packageVersion(fromPackageInfo xml: String) -> String? {
        let pattern = "pkg-info[^>]*\\sversion=\"([^\"]+)\""

        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(
                in: xml,
                range: NSRange(xml.startIndex..<xml.endIndex, in: xml)
              ),
              match.numberOfRanges == 2,
              let range = Range(match.range(at: 1), in: xml)
        else {
            return nil
        }

        let version = String(xml[range])

        return validVersion(version) ? version : nil
    }

    /// Read the version from a product archive's Distribution file. The
    /// Enterprise package is a product archive, so it has no top-level
    /// PackageInfo; the version lives on the pkg-ref element instead.
    public static func packageVersion(fromDistribution xml: String) -> String? {
        let pattern = "pkg-ref[^>]*\\sversion=\"([^\"]+)\""

        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(
                in: xml,
                range: NSRange(xml.startIndex..<xml.endIndex, in: xml)
              ),
              match.numberOfRanges == 2,
              let range = Range(match.range(at: 1), in: xml)
        else {
            return nil
        }

        let version = String(xml[range])

        return validVersion(version) ? version : nil
    }

    public static func editionMatches(_ edition: String?, expected: String) -> Bool {
        guard let edition, !edition.isEmpty else {
            return true
        }

        return edition.lowercased() == expected.lowercased()
    }

    /// A control plane can briefly serve the previous package while its release
    /// cache catches up. The checksum already proved the package is authentic,
    /// so accept it when it is newer than the running app even if the header
    /// still carries the newer version.
    public static func acceptsDownloadedVersion(
        _ packageVersion: String,
        expected: String?,
        current: String
    ) -> Bool {
        guard let expected, !expected.isEmpty else {
            return true
        }

        if packageVersion == expected {
            return true
        }

        return VersionComparator.compare(packageVersion, current) == .orderedDescending
    }

    private static func hexData(_ text: String) -> Data? {
        guard text.count.isMultiple(of: 2) else {
            return nil
        }

        var data = Data(capacity: text.count / 2)
        var index = text.startIndex

        while index < text.endIndex {
            guard let next = text.index(index, offsetBy: 2, limitedBy: text.endIndex),
                  let byte = UInt8(text[index..<next], radix: 16)
            else {
                return nil
            }

            data.append(byte)
            index = next
        }

        return data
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
