import Foundation

/// Read the version a signed package declares about itself.
///
/// The version lives in `PackageInfo` for a component package and in
/// `Distribution` for a product archive, so the package is expanded and both
/// files are checked.
public enum PackageVersionReader {
    public static func version(at url: URL) async -> String? {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("hammer-update-\(UUID().uuidString)", isDirectory: true)
        let expanded = directory.appendingPathComponent("expanded", isDirectory: true)

        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        // pkgutil creates the destination itself and fails with "File exists"
        // when the directory is already there, but it does not create the
        // parent of that destination.
        do {
            try FileManager.default.createDirectory(
                at: directory,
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
}
