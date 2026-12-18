import Foundation

/// Read the version a signed package declares about itself.
///
/// The version lives in `PackageInfo` for a component package and in
/// `Distribution` for a product archive, so the package is expanded and both
/// files are checked.
public enum PackageVersionReader {
    public enum Failure: Error, Sendable {
        /// The package could not be expanded. The detail is safe to show.
        case unreadable(String)

        public var detail: String {
            switch self {
            case .unreadable(let detail):
                return detail
            }
        }
    }

    public static func read(at url: URL) async -> Result<String, Failure> {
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
            return .failure(.unreadable(error.localizedDescription))
        }

        let result = await ProcessRunner.run(
            executable: "/usr/sbin/pkgutil",
            arguments: ["--expand", url.path, expanded.path],
            timeout: 120
        )

        switch result {
        case .failure(let error):
            return .failure(.unreadable(error.message))
        case .success:
            break
        }

        if let version = version(in: expanded) {
            return .success(version)
        }

        return .failure(.unreadable("The package does not declare a version."))
    }

    public static func version(at url: URL) async -> String? {
        switch await read(at: url) {
        case .success(let version):
            return version
        case .failure:
            return nil
        }
    }

    private static func version(in expanded: URL) -> String? {
        let info = expanded.appendingPathComponent("PackageInfo")

        if let xml = try? String(contentsOf: info, encoding: .utf8),
           let version = UpdateManifestPolicy.packageVersion(fromPackageInfo: xml) {
            return version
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
