import AppKit
import CryptoKit
import Darwin
import Foundation
import HammerMenuCore
import ServiceManagement

struct AppToast: Identifiable, Equatable {
    enum Kind: Equatable {
        case progress
        case success
        case info
        case error
    }

    let id = UUID()
    let title: String
    let detail: String?
    let kind: Kind
}

@MainActor
final class StatusModel: ObservableObject {
    static let shared = StatusModel()

    @Published var status: StatusReport?
    @Published var error: String?
    @Published var actionMessage: String?
    @Published var loading = false
    @Published var running = false
    @Published var deferring = false
    @Published var launchAtLogin = false
    @Published var notificationsEnabled = false
    @Published var lastChecked: Date?
    @Published var runStartedAt: Date?
    @Published var enginePath = Config.patchEngineBinary
    @Published var engineAvailable = Config.isExecutable(Config.patchEngineBinary)
    @Published var doctorReport: DoctorReport?
    @Published var doctorLoading = false
    @Published var doctorError: String?
    @Published var availableRelease: ReleaseInfo?
    @Published var checkingForUpdates = false
    @Published var updateCheckMessage: String?
    @Published var installingUpdate = false
    @Published var updateInstallMessage: String?
    @Published var latestEnterpriseRelease: EnterpriseRelease?
    @Published var enterpriseUpdateAvailable = false
    @Published var enterpriseUpdateProgress: Double?
    /// Set by the menu bar context menu before the popover opens.
    @Published var openSettingsOnNextShow = false
    @Published var showOverviewOnNextShow = false
    @Published var autoCheckUpdates = true
    @Published var edition: Edition = .community
    @Published var capabilities: Capabilities = .community
    @Published var licenseState: LicenseState = .community
    @Published var enrollment: Enrollment?
    @Published var enrolling = false
    @Published var enrollmentError: String?
    @Published var checkingPosture = false
    @Published var pqReport: PqReport?
    @Published var runningPqReport = false
    @Published var runningPqAttest = false
    @Published var hasLoadedOnce = false
    @Published var toast: AppToast?
    private var downloadDelegate: DownloadProgressDelegate?

    private let notificationsKey = "HammerMenu.notificationsEnabled"
    private let autoCheckKey = "HammerMenu.autoCheckUpdates"
    private let lastUpdateCheckKey = "HammerMenu.lastUpdateCheck"
    private let licenseRevokedKey = "HammerMenu.licenseRevoked"
    private let lastEnrollmentReportKey = "HammerMenu.lastEnrollmentReport"
    private let isPreview: Bool
    private var runHandle: ProcessHandle?
    private var refreshTask: Task<Void, Never>?
    private var previousPendingCount = 0
    private var toastTask: Task<Void, Never>?

    init(autoRefresh: Bool = true, isPreview: Bool = false) {
        #if DEBUG
            let demoArgument = ProcessInfo.processInfo.arguments.contains("--demo")
        #else
            let demoArgument = false
        #endif
        let demo = isPreview || demoArgument

        self.isPreview = demo
        notificationsEnabled = UserDefaults.standard.bool(forKey: notificationsKey)
        autoCheckUpdates = UserDefaults.standard.object(forKey: autoCheckKey) as? Bool ?? true
        refreshLaunchAtLogin()
        refreshEdition()
        enrollment = EnrollmentStore.load()

        if demo {
            if edition == .enterprise {
                capabilities = .enterprise
                licenseState = .licensed(.preview)
            }
            status = PreviewData.status
            doctorReport = PreviewData.doctor
            engineAvailable = true
            lastChecked = Date()
            hasLoadedOnce = true
            return
        }

        if autoRefresh {
            refresh()
            Task {
                await autoCheckIfDue()
            }
        }
    }

    static func preview(status: StatusReport? = PreviewData.status) -> StatusModel {
        let model = StatusModel(autoRefresh: false, isPreview: true)
        model.status = status
        model.lastChecked = Date()
        model.engineAvailable = status != nil
        model.doctorReport = PreviewData.doctor
        return model
    }

    var isUpToDate: Bool {
        status?.isUpToDate == true
    }

    var allPendingDeferred: Bool {
        guard let status, !status.pendingUpdates.isEmpty else {
            return false
        }

        let now = Int(Date().timeIntervalSince1970)

        return status.pendingUpdates.allSatisfy { ($0.deferUntil ?? 0) > now }
    }

    var nextDeferral: Int? {
        let now = Int(Date().timeIntervalSince1970)

        return status?.pendingUpdates
            .compactMap(\.deferUntil)
            .filter { $0 > now }
            .min()
    }

    var needsSetup: Bool {
        status == nil && !engineAvailable
    }

    var engineVersion: String? {
        status?.engineVersion
    }

    var engineVersionMismatch: Bool {
        guard let engineVersion,
              engineVersion != "dev",
              Brand.version != "dev"
        else {
            return false
        }

        return VersionComparator.compare(engineVersion, Brand.version) != .orderedSame
    }

    func refresh() {
        Task {
            await refreshNow()
        }
    }

    func showToast(
        title: String,
        detail: String? = nil,
        kind: AppToast.Kind = .info,
        duration: TimeInterval? = 4,
        notify: Bool = false
    ) {
        toastTask?.cancel()
        let next = AppToast(title: title, detail: detail, kind: kind)
        toast = next

        if notify, notificationsEnabled, edition == .enterprise {
            NotificationService.shared.send(
                title: title,
                body: detail ?? ""
            )
        }

        guard let duration else {
            return
        }

        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else {
                return
            }

            if self?.toast?.id == next.id {
                self?.toast = nil
            }
        }
    }

    func dismissToast() {
        toastTask?.cancel()
        toast = nil
    }

    func checkNow() async {
        showToast(
            title: "Checking…",
            detail: "Sending a fresh report.",
            kind: .progress,
            duration: nil
        )
        await reportEnrollment(force: true)
        await refreshNow(userInitiated: true)
    }

    func refreshNow(userInitiated: Bool = false) async {
        guard !isPreview, !loading else {
            return
        }

        if userInitiated {
            showToast(
                title: "Checking…",
                detail: "Reading local status.",
                kind: .progress,
                duration: nil
            )
        }

        refreshEdition()
        Task { await self.checkLicenseStatus() }
        Task { await self.refreshEnterpriseRelease() }
        loading = true
        defer {
            loading = false
            hasLoadedOnce = true
        }

        let path = Config.patchEngineBinary
        enginePath = path
        engineAvailable = Config.isExecutable(path)

        let result = await ProcessRunner.run(
            executable: path,
            arguments: statusArguments,
            timeout: 12,
            environment: engineEnvironment
        )

        switch result {
        case .success(let output):
            do {
                let report = try JSONDecoder().decode(
                    StatusReport.self,
                    from: Data(output.stdout.utf8)
                )

                let previous = previousPendingCount
                status = report
                loadPqReport()
                error = nil
                lastChecked = Date()
                previousPendingCount = report.pendingCount

                if userInitiated {
                    showToast(
                        title: report.isUpToDate ? "Everything is current" : "Updates ready",
                        detail: report.isUpToDate
                            ? "No pending app updates."
                            : "\(Format.count(report.pendingCount, "app")) ready to update.",
                        kind: report.isUpToDate ? .success : .info,
                        duration: 4,
                        notify: true
                    )
                } else if notificationsEnabled, report.pendingCount > previous {
                    NotificationService.shared.send(
                        title: "Updates ready",
                        body: "\(Format.count(report.pendingCount, "app")) can be updated."
                    )
                }
            } catch {
                self.error = "The engine returned status the app could not read. \(error.localizedDescription)"

                if userInitiated {
                    showToast(
                        title: "Status check failed",
                        detail: error.localizedDescription,
                        kind: .error,
                        duration: 6,
                        notify: true
                    )
                }
            }

        case .failure(let failure):
            error = friendlyMessage(failure)
            lastChecked = Date()

            if userInitiated {
                showToast(
                    title: "Status check failed",
                    detail: failure.message,
                    kind: .error,
                    duration: 6,
                    notify: true
                )
            }
        }
    }

    func runUpdate() {
        guard (status?.pendingCount ?? 0) > 0 else {
            actionMessage = "Everything is up to date."
            return
        }

        run(
            arguments: ["run"],
            successMessage: "Update finished. Refreshing status…",
            notificationTitle: "Update finished",
            notificationBody: "Hammer Control finished the run."
        )
    }

    func runAppUpdate(appId: String, appName: String) {
        run(
            arguments: ["run", "--app", appId],
            successMessage: "\(appName) update finished. Refreshing status…",
            notificationTitle: "\(appName) updated",
            notificationBody: "The update finished."
        )
    }

    private func run(
        arguments: [String],
        successMessage: String,
        notificationTitle: String,
        notificationBody: String
    ) {
        guard !isPreview, !running else {
            return
        }

        running = true
        runStartedAt = Date()
        actionMessage = nil
        error = nil

        let handle = ProcessHandle()
        runHandle = handle
        let path = Config.patchEngineBinary

        Task {
            let result = await ProcessRunner.run(
                executable: path,
                arguments: arguments,
                timeout: nil,
                handle: handle,
                environment: engineEnvironment
            )

            running = false
            runHandle = nil
            runStartedAt = nil

            switch result {
            case .success:
                actionMessage = successMessage
                showToast(
                    title: notificationTitle,
                    detail: notificationBody,
                    kind: .success,
                    duration: 5,
                    notify: true
                )
            case .failure(let failure):
                if case .cancelled = failure {
                    actionMessage = "Update cancelled."
                    showToast(
                        title: "Update cancelled",
                        detail: nil,
                        kind: .info,
                        duration: 3
                    )
                } else {
                    error = failure.message
                    showToast(
                        title: "Update failed",
                        detail: failure.message,
                        kind: .error,
                        duration: 6,
                        notify: true
                    )
                }
            }

            refresh()
        }
    }

    func runDoctor() async {
        guard !isPreview, !doctorLoading else {
            return
        }

        doctorLoading = true
        doctorError = nil

        let result = await ProcessRunner.run(
            executable: Config.patchEngineBinary,
            arguments: ["doctor", "--json"],
            timeout: 30,
            allowNonZero: true
        )

        switch result {
        case .success(let output):
            do {
                doctorReport = try JSONDecoder().decode(
                    DoctorReport.self,
                    from: Data(output.stdout.utf8)
                )
            } catch {
                doctorError = "Could not read the diagnostics output. \(error.localizedDescription)"
            }
        case .failure(let failure):
            doctorError = failure.message
        }

        doctorLoading = false
    }

    /// Refresh the local posture, send it to the control plane, then read the
    /// new state so a firewall or app change is visible immediately.
    func checkPostureNow() async {
        guard !checkingPosture else {
            return
        }

        checkingPosture = true
        defer { checkingPosture = false }

        showToast(
            title: "Checking posture…",
            detail: "Reading FileVault, firewall, SIP, macOS and apps.",
            kind: .progress,
            duration: nil
        )

        await refreshNow()
        await reportEnrollment(force: true)
        await refreshNow()

        guard let posture = status?.posture else {
            showToast(
                title: "Posture unavailable",
                detail: "The engine did not return posture data.",
                kind: .error,
                duration: 6,
                notify: true
            )
            return
        }

        let failing = [
            posture.osCurrent,
            posture.appsCurrent,
            posture.filevault,
            posture.firewall,
            posture.sip,
        ]
        .filter { !$0 }
        .count

        showToast(
            title: failing == 0 ? "Posture is clean" : "\(failing) checks need attention",
            detail: failing == 0
                ? "All five checks pass."
                : "Open Posture to review the fixes.",
            kind: failing == 0 ? .success : .info,
            duration: 5,
            notify: true
        )
    }

    func checkForUpdates(automatic: Bool = false) async {
        guard !isPreview, !checkingForUpdates else {
            return
        }

        guard capabilities.selfUpdate else {
            updateCheckMessage = "Updates are managed by your administrator."

            if !automatic {
                showToast(
                    title: "Updates are managed",
                    detail: "Your administrator controls the app version.",
                    kind: .info,
                    duration: 4
                )
            }

            return
        }

        checkingForUpdates = true
        updateCheckMessage = nil

        if !automatic {
            showToast(
                title: "Checking for updates…",
                detail: "Contacting the release feed.",
                kind: .progress,
                duration: nil
            )
        }

        do {
            let release = try await UpdateChecker.latest()
            availableRelease = release
            UserDefaults.standard.set(Date(), forKey: lastUpdateCheckKey)

            if release.isNewer {
                updateCheckMessage = "Hammer Control \(release.version) is available."

                if !automatic {
                    showToast(
                        title: "Hammer Control \(release.version) is available",
                        detail: "Open the update to install it.",
                        kind: .info,
                        duration: 5,
                        notify: true
                    )
                }
            } else if !automatic {
                updateCheckMessage = "You are on the latest version."
                showToast(
                    title: "You are on the latest version",
                    detail: "Hammer Control \(Brand.version).",
                    kind: .success,
                    duration: 4,
                    notify: true
                )
            }
        } catch {
            if !automatic {
                updateCheckMessage = "Could not check for updates. \(error.localizedDescription)"
                showToast(
                    title: "Update check failed",
                    detail: error.localizedDescription,
                    kind: .error,
                    duration: 6,
                    notify: true
                )
            }
        }

        checkingForUpdates = false
    }

    func autoCheckIfDue() async {
        guard !isPreview, autoCheckUpdates, Brand.version != "dev", capabilities.selfUpdate else {
            return
        }

        if let last = UserDefaults.standard.object(forKey: lastUpdateCheckKey) as? Date,
           Date().timeIntervalSince(last) < 86_400
        {
            return
        }

        await checkForUpdates(automatic: true)
    }

    func setAutoCheckUpdates(_ enabled: Bool) {
        autoCheckUpdates = enabled
        UserDefaults.standard.set(enabled, forKey: autoCheckKey)

        if enabled {
            Task {
                await autoCheckIfDue()
            }
        }
    }

    func installUpdate() {
        guard capabilities.selfUpdate,
              let release = availableRelease,
              release.isNewer,
              release.pkgURL != nil,
              !installingUpdate
        else {
            return
        }

        installingUpdate = true
        updateInstallMessage = nil
        error = nil

        Task {
            do {
                let pkg = try await UpdateInstaller.prepare(release)
                updateInstallMessage = "Verified. Installer opened. Hammer Control restarts when the install finishes."
                NSWorkspace.shared.open(pkg)
            } catch {
                updateInstallMessage = "Update failed: \(error.localizedDescription)"
            }

            installingUpdate = false
        }
    }

    func deferUpdates(appId: String? = nil, period: DeferPeriod) {
        guard !isPreview, !deferring, !running else {
            return
        }

        deferring = true
        actionMessage = nil
        error = nil

        var arguments = ["defer"]

        if let appId {
            arguments.append(contentsOf: ["--app", appId])
        }

        arguments.append(contentsOf: ["--for", period.rawValue])

        Task {
            let result = await ProcessRunner.run(
                executable: Config.patchEngineBinary,
                arguments: arguments,
                timeout: 15
            )

            deferring = false

            switch result {
            case .success:
                actionMessage = "Deferred for \(period.label.lowercased())."
                refresh()
            case .failure(let failure):
                error = failure.message
            }
        }
    }

    func cancelRun() {
        runHandle?.cancel()
        actionMessage = "Cancelling…"
    }

    func saveSettings(enginePath: String, hammerURL: String) async -> Bool {
        let path = enginePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = hammerURL.trimmingCharacters(in: .whitespacesAndNewlines)

        guard Config.isExecutable(path) else {
            error = "Choose an executable hammer-control binary."
            return false
        }

        if !url.isEmpty {
            guard let parsed = URL(string: url), let scheme = parsed.scheme?.lowercased(),
                  scheme == "https" || (scheme == "http" && parsed.host == "localhost")
            else {
                error = "The control plane URL must use https, or http on localhost."
                return false
            }
        }

        do {
            try Config.update([
                "HAMMER_CONTROL_BIN": path,
                "HAMMER_URL": url,
            ])
        } catch {
            self.error = "Could not save settings: \(error.localizedDescription)"
            return false
        }

        self.enginePath = path
        engineAvailable = true
        actionMessage = "Settings saved."
        showToast(title: "Settings saved", kind: .success)
        await refreshNow()
        return true
    }

    func useEnginePath(_ path: String) async {
        self.enginePath = path
        engineAvailable = Config.isExecutable(path)
        _ = await saveSettings(enginePath: path, hammerURL: Config.hammerURL?.absoluteString ?? "")
    }

    func refreshEdition() {
        if EditionResolver.compiledEdition == .enterprise,
           UserDefaults.standard.bool(forKey: licenseRevokedKey)
        {
            edition = .enterprise
            capabilities = .locked
            licenseState = .invalid("This organization has been deleted or revoked.")
            return
        }

        let resolved = EditionResolver.resolve()
        edition = resolved.edition
        capabilities = resolved.capabilities
        licenseState = resolved.state
    }

    /// An enrolled Mac checks that the organization still exists and renews the
    /// signed license while it is online. Only an explicit 401 or 403 revokes;
    /// a network failure keeps the current license until it expires.
    func checkLicenseStatus() async {
        guard EditionResolver.compiledEdition == .enterprise,
              !isPreview,
              let enrollment,
              let url = URL(
                string: enrollment.controlPlaneURL.trimmingCharacters(
                    in: CharacterSet(charactersIn: "/")
                ) + "/v1/license"
              )
        else {
            return
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(enrollment.ingestToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse
        else {
            return
        }

        switch http.statusCode {
        case 200:
            struct Response: Decodable {
                let license: EnterpriseLicense
            }

            guard let payload = try? JSONDecoder().decode(Response.self, from: data),
                  let verified = try? LicenseVerifier.verify(payload.license)
            else {
                return
            }

            try? Self.writeLicense(verified)
            UserDefaults.standard.set(false, forKey: licenseRevokedKey)
            refreshEdition()
            syncEnrollmentOrganizationName()
        case 401, 403:
            UserDefaults.standard.set(true, forKey: licenseRevokedKey)
            refreshEdition()
        default:
            break
        }
    }

    /// The enrollment file is a snapshot from claim time. When the signed
    /// license carries a newer organization name, keep the file in step.
    private func syncEnrollmentOrganizationName() {
        guard case .licensed(let license) = licenseState,
              let enrollment,
              enrollment.organization.name != license.organization
        else {
            return
        }

        let updated = Enrollment(
            organization: Enrollment.Organization(
                name: license.organization,
                publicId: enrollment.organization.publicId
            ),
            user: enrollment.user,
            environment: enrollment.environment,
            controlPlaneURL: enrollment.controlPlaneURL,
            dashboardURL: enrollment.dashboardURL,
            ingestToken: enrollment.ingestToken,
            catalogURL: enrollment.catalogURL,
            catalogPQPublicKey: enrollment.catalogPQPublicKey,
            checkIntervalHours: enrollment.checkIntervalHours,
            reportIntervalMinutes: enrollment.reportIntervalMinutes,
            pqReportIntervalMinutes: enrollment.pqReportIntervalMinutes,
            enrolledAt: enrollment.enrolledAt
        )

        try? EnrollmentStore.save(updated)
        self.enrollment = updated
    }

    func refreshLaunchAtLogin() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }

            actionMessage = enabled
                ? "Hammer Control will open at login."
                : "Login item removed."
        } catch {
            self.error = "Login item: \(error.localizedDescription)"
        }

        refreshLaunchAtLogin()
    }

    func setNotificationsEnabled(_ enabled: Bool) async {
        if enabled {
            let granted = await NotificationService.shared.requestAuthorization()

            guard granted else {
                notificationsEnabled = false
                UserDefaults.standard.set(false, forKey: notificationsKey)
                error = "Notifications are off. Enable Hammer Control in System Settings."
                showToast(
                    title: "Notifications are off",
                    detail: "Enable Hammer Control in System Settings.",
                    kind: .info,
                    duration: 5
                )
                openNotificationSettings()
                return
            }
        }

        notificationsEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: notificationsKey)
    }

    /// Open the notification pane for this app. The id variant selects the app
    /// where macOS supports it; the plain pane is the fallback.
    func openNotificationSettings() {
        let bundleID = Bundle.main.bundleIdentifier ?? ""
        let candidates = [
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(bundleID)",
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.notifications",
        ]

        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    /// Environment passed to the engine, including the claim's catalog key on
    /// a self-serve Mac that has no managed profile.
    private var engineEnvironment: [String: String] {
        var environment = Config.dialogEnvironment
        environment["HAMMER_CONTROL_SUPPORT_DIR"] = Config.supportDirectory.path
        environment["HAMMER_CONTROL_LOG_DIR"] = Config.logsDirectory.path
        environment["HAMMER_CONTROL_HELPER_SOCKET"] = Config.helperSocketPath

        if let key = enrollment?.catalogPQPublicKey, !key.isEmpty {
            environment["HAMMER_CONTROL_CATALOG_PQ_PUBKEY"] = key
        }

        return environment
    }

    private var statusArguments: [String] {
        var arguments = ["status", "--json"]

        if let catalog = enrollment?.catalogURL, !catalog.isEmpty {
            arguments += ["--catalog", catalog]
        }

        return arguments
    }

    func claimEnrollment(code: String) async {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !isPreview, !enrolling, !trimmed.isEmpty else {
            return
        }

        enrolling = true
        enrollmentError = nil

        defer { enrolling = false }

        let endpoint = ProcessInfo.processInfo.environment["HAMMER_ENROLLMENT_URL"]
            ?? "https://api.hammercontrol.com/v1/enroll/claim"

        guard let url = URL(string: endpoint) else {
            enrollmentError = "The enrollment endpoint is invalid."
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let hostname = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        var body: [String: String] = ["code": trimmed, "hostname": hostname]

        if let model = Self.hardwareModel() {
            body["model"] = model
        }

        if let serial = Self.hardwareSerial() {
            body["serial"] = serial
        }

        request.httpBody = try? JSONEncoder().encode(body)

        do {
            let (data, response) = try await URLSession.shared.data(for: request)

            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw EnrollmentClaimError(
                    message: Self.claimError(from: data) ?? "The code was not accepted."
                )
            }

            let claim = try JSONDecoder().decode(EnrollmentClaimResponse.self, from: data)

            try Self.writeLicense(claim.license)

            let enrollment = Enrollment(
                organization: claim.organization,
                user: claim.user,
                environment: claim.environment,
                controlPlaneURL: claim.controlPlaneURL,
                dashboardURL: claim.dashboardURL ?? "https://app.hammercontrol.com",
                ingestToken: claim.ingestToken,
                catalogURL: claim.catalogURL,
                catalogPQPublicKey: claim.catalogPQPublicKey,
                checkIntervalHours: claim.checkIntervalHours,
                reportIntervalMinutes: claim.reportIntervalMinutes,
                pqReportIntervalMinutes: claim.pqReportIntervalMinutes,
                enrolledAt: ISO8601DateFormatter().string(from: Date())
            )

            try EnrollmentStore.save(enrollment)
            self.enrollment = enrollment

            installCatalogKeyForHelper(claim.catalogPQPublicKey)

            try Config.update([
                "HAMMER_CONTROL_BIN": Config.patchEngineBinary,
                "HAMMER_URL": enrollment.dashboardURL,
            ])

            refreshEdition()
            await reportEnrollment(force: true)
            await refreshNow()
        } catch {
            enrollmentError = error.localizedDescription
        }
    }

    /// A self-serve Mac has no managed profile. Write the environment catalog
    /// key to a root-owned file so the privileged helper trusts it too.
    private func installCatalogKeyForHelper(_ key: String?) {
        guard let key, !key.isEmpty, key.allSatisfy(\.isHexDigit) else {
            return
        }

        // The key is hex, so it needs no shell quoting. Writing it inline avoids
        // a race on a user-writable temporary file.
        let directory = Config.helperSupportDirectory
        let destination = Config.catalogKeyPath
        let source = "do shell script \"/usr/bin/install -d -m 755 '\(directory)' && /bin/echo '\(key)' > '\(destination)' && /usr/sbin/chown root:wheel '\(destination)' && /bin/chmod 644 '\(destination)'\" with administrator privileges"

        var details: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&details)

        if let details, details.count > 0 {
            actionMessage = "Connected. Approve the administrator prompt next time to allow updates on this Mac."
        }
    }

    func reportEnrollment(force: Bool = false) async {
        guard capabilities.fleetReporting, case .licensed = licenseState, let enrollment else {
            return
        }

        var environment = engineEnvironment
        environment["HAMMER_URL"] = enrollment.controlPlaneURL
        environment["HAMMER_INGEST_TOKEN"] = enrollment.ingestToken

        if let catalog = enrollment.catalogURL, !catalog.isEmpty {
            environment["HAMMER_CONTROL_CATALOG_URL"] = catalog
        }

        var arguments = ["report"]

        if force {
            arguments.append("--force")
        }

        if let catalog = enrollment.catalogURL, !catalog.isEmpty {
            arguments += ["--catalog", catalog]
        }

        _ = await ProcessRunner.run(
            executable: Config.patchEngineBinary,
            arguments: arguments,
            timeout: 60,
            environment: environment,
            allowNonZero: true
        )

        UserDefaults.standard.set(Date(), forKey: lastEnrollmentReportKey)
    }

    func reportIfDue() async {
        guard capabilities.fleetReporting, case .licensed = licenseState, let enrollment else {
            return
        }

        let interval = TimeInterval(max(1, enrollment.reportIntervalMinutes ?? 5) * 60)

        if let last = UserDefaults.standard.object(forKey: lastEnrollmentReportKey) as? Date,
           Date().timeIntervalSince(last) < interval
        {
            return
        }

        await reportEnrollment()
    }

    private static func writeLicense(_ license: EnterpriseLicense) throws {
        let url = URL(fileURLWithPath: LicenseStore.localPath)

        try Config.ensureSupportDirectory()

        let data = try JSONEncoder().encode(license)
        try data.write(to: url, options: [.atomic])
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: url.path
        )
    }

    private static func hardwareSerial() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/ioreg")
        process.arguments = ["-rd1", "-c", "IOPlatformExpertDevice"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
        } catch {
            return nil
        }

        process.waitUntilExit()

        let data = pipe.fileHandleForReading.readDataToEndOfFile()

        guard let output = String(data: data, encoding: .utf8),
              let range = output.range(of: "\"IOPlatformSerialNumber\" = \"")
        else {
            return nil
        }

        let rest = output[range.upperBound...]

        guard let end = rest.firstIndex(of: "\"") else {
            return nil
        }

        let serial = String(rest[..<end]).trimmingCharacters(in: .whitespacesAndNewlines)

        return serial.isEmpty ? nil : serial
    }

    private static func hardwareModel() -> String? {
        var size = 0

        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else {
            return nil
        }

        var buffer = [CChar](repeating: 0, count: size)

        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else {
            return nil
        }

        return String(cString: buffer)
    }

    private static func claimError(from data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        if let message = object["message"] as? String, !message.isEmpty {
            return message
        }

        if let errors = object["errors"] as? [String: Any],
           let values = errors["code"] as? [String],
           let first = values.first
        {
            return first
        }

        return nil
    }

    func startAutoRefresh() {
        guard !isPreview, refreshTask == nil else {
            return
        }

        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))

                guard !Task.isCancelled, let self else {
                    break
                }

                await self.refreshNow()
                await self.reportIfDue()
            }
        }
    }

    func stopAutoRefresh() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    func refreshEnterpriseRelease() async {
        guard edition == .enterprise, let enrollment,
              let base = URL(
                  string: enrollment.controlPlaneURL.trimmingCharacters(in: .whitespacesAndNewlines)
              )
        else {
            latestEnterpriseRelease = nil
            enterpriseUpdateAvailable = false
            return
        }

        var request = URLRequest(
            url: base.appendingPathComponent("v1/downloads/macos/enterprise/version")
        )
        request.setValue("Bearer \(enrollment.ingestToken)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 20

        do {
            let (data, response) = try await URLSession.shared.data(for: request)

            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return
            }

            let release = try JSONDecoder().decode(EnterpriseRelease.self, from: data)
            latestEnterpriseRelease = release
            enterpriseUpdateAvailable =
                VersionComparator.compare(release.version, Brand.version) == .orderedDescending
        } catch {
            // Keep the last known state when the control plane is unreachable.
        }
    }

    var enterpriseDownloadURL: URL? {
        let base = enrollment?.dashboardURL
            ?? Config.hammerURL?.absoluteString
            ?? "https://app.hammercontrol.com"

        guard let url = URL(string: base.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }

        return url.appendingPathComponent("downloads/macos/enterprise")
    }

    func downloadLatestEnterprise() {
        guard !installingUpdate else {
            return
        }

        guard let enrollment else {
            openEnterpriseDownloadPage()
            return
        }

        guard let base = URL(string: enrollment.controlPlaneURL.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            error = "Your organization connection is not configured."
            showToast(
                title: "Download failed",
                detail: "Your organization connection is not configured.",
                kind: .error,
                duration: 6
            )
            return
        }

        let url = base.appendingPathComponent("v1/downloads/macos/enterprise")
        enterpriseUpdateProgress = 0

        showToast(
            title: "Downloading Enterprise…",
            detail: "Verifying the signed package.",
            kind: .progress,
            duration: nil
        )

        Task {
            await downloadEnterpriseUpdate(url, token: enrollment.ingestToken)
        }
    }

    private func openEnterpriseDownloadPage() {
        guard let url = enterpriseDownloadURL else {
            error = "Your organization connection is not configured."
            return
        }

        NSWorkspace.shared.open(url)
    }

    private func downloadEnterpriseUpdate(_ url: URL, token: String) async {
        installingUpdate = true
        updateInstallMessage = nil
        defer {
            installingUpdate = false
            downloadDelegate = nil
        }

        do {
            var request = URLRequest(url: url)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.timeoutInterval = 120

            let result = await withCheckedContinuation { continuation in
                let delegate = DownloadProgressDelegate(
                    onProgress: { [weak self] progress in
                        Task { @MainActor in
                            self?.enterpriseUpdateProgress = progress
                        }
                    },
                    onFinish: { result in
                        continuation.resume(returning: result)
                    }
                )

                downloadDelegate = delegate
                delegate.start(request)
            }

            let (temporary, response) = try result.get()

            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw UpdateInstallError(message: "The Enterprise download failed.")
            }

            enterpriseUpdateProgress = 1

            let version = http.value(forHTTPHeaderField: "X-Hammer-Version")?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let expected = http.value(forHTTPHeaderField: "X-Hammer-SHA256")?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()

            let data = try Data(contentsOf: temporary)

            if let expected, !expected.isEmpty {
                let actual = SHA256.hash(data: data)
                    .map { String(format: "%02x", $0) }
                    .joined()

                guard actual == expected else {
                    throw UpdateInstallError(message: "The Enterprise package checksum does not match.")
                }
            }

            let directory = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Caches/hammer-control-enterprise/updates", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

            let name = http.suggestedFilename
                ?? "HammerControl-Enterprise-\(version ?? "latest").pkg"
            let destination = directory.appendingPathComponent(name)

            if FileManager.default.fileExists(atPath: destination.path) {
                try? FileManager.default.removeItem(at: destination)
            }

            try FileManager.default.moveItem(at: temporary, to: destination)

            if let version, !version.isEmpty {
                let packageVersion: String

                switch await PackageVersionReader.read(at: destination) {
                case .success(let read):
                    packageVersion = read
                case .failure(let error):
                    throw UpdateInstallError(
                        message: "The Enterprise package version could not be read. \(error.detail)"
                    )
                }

                guard UpdateManifestPolicy.acceptsDownloadedVersion(
                    packageVersion,
                    expected: version,
                    current: Brand.version
                ) else {
                    throw UpdateInstallError(
                        message: "The control plane served an older package. Try again in a minute."
                    )
                }
            }

            try await verifyDownloadedPackage(destination)

            updateInstallMessage = "Verified. Installer opened."
            NSWorkspace.shared.open(destination)
            showToast(
                title: "Installer opened",
                detail: "Finish the install in Installer.",
                kind: .success,
                duration: 5
            )
        } catch {
            updateInstallMessage = "Update failed: \(error.localizedDescription)"
            showToast(
                title: "Update failed",
                detail: error.localizedDescription,
                kind: .error,
                duration: 6,
                notify: true
            )
        }
    }

    private func verifyDownloadedPackage(_ path: URL) async throws {
        let signature = await ProcessRunner.run(
            executable: "/usr/sbin/pkgutil",
            arguments: ["--check-signature", path.path],
            timeout: 30
        )

        switch signature {
        case .failure(let error):
            throw UpdateInstallError(message: "The package signature is not valid. \(error.message)")
        case .success(let output):
            guard UpdateManifestPolicy.teamID(fromPkgutilOutput: output.stdout) == "PU4229499S" else {
                throw UpdateInstallError(message: "The package was not signed by the Hammer Control team.")
            }
        }

        let assessment = await ProcessRunner.run(
            executable: "/usr/sbin/spctl",
            arguments: ["--assess", "--type", "install", "-vv", path.path],
            timeout: 30
        )

        if case .failure(let error) = assessment {
            throw UpdateInstallError(message: "macOS did not accept the package. \(error.message)")
        }
    }

    func openHammerControl() {
        if let url = Config.hammerURL {
            NSWorkspace.shared.open(url)
        } else {
            error = "HAMMER_URL is not configured."
        }
    }

    func openLogs() {
        try? FileManager.default.createDirectory(
            at: Config.logsDirectory,
            withIntermediateDirectories: true
        )
        NSWorkspace.shared.open(Config.logsDirectory)
    }

    func openConfigFile() {
        NSWorkspace.shared.activateFileViewerSelecting([Config.reportConfigURL])
    }

    func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    func copyDiagnostics() {
        var lines = [
            "\(Brand.name) \(Brand.version) (\(Brand.build))",
            "Engine: \(Config.patchEngineBinary)",
            "Control plane: \(Config.hammerURL?.absoluteString ?? "not set")",
            "Config: \(Config.reportConfigURL.path)",
            "Last checked: \(lastChecked.map { Format.timestamp($0) } ?? "never")",
        ]

        if let status {
            lines.append("Engine version: \(status.engineVersion)")
            lines.append("Pending: \(status.pendingCount)")
            lines.append("Deferrals left: \(status.deferralsLeft)")
            lines.append("Last run: \(status.lastRun.map(String.init) ?? "never")")
            lines.append("Last error: \(status.lastError ?? "none")")

            if let catalog = status.catalog {
                lines.append("Catalog: \(catalog.source)")
                lines.append("Catalog digest: \(catalog.digest)")
            }
        }

        if let error {
            lines.append("App error: \(error)")
        }

        if let status, let json = try? JSONEncoder().encode(status),
           let text = String(data: json, encoding: .utf8)
        {
            lines.append("")
            lines.append("Status JSON:")
            lines.append(text)
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(lines.joined(separator: "\n"), forType: .string)
        actionMessage = "Diagnostics copied."
    }

    #if !ENTERPRISE
    func uninstall() {
        guard let script = Bundle.main.url(forResource: "uninstall", withExtension: "sh") else {
            error = "Uninstall is available from the installed app in /Applications."
            return
        }

        let escaped = script.path
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let source =
            "do shell script \"/bin/sh \" & quoted form of \"\(escaped) --edition \(Config.editionKey)\" with administrator privileges"

        var details: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&details)

        if let details, details.count > 0 {
            error = "Uninstall failed: \(details[NSAppleScript.errorMessage] ?? "unknown error")"
            return
        }

        NSApp.terminate(nil)
    }
    #endif

    func quit() {
        NSApp.terminate(nil)
    }

    func runPqReport() async {
        guard !isPreview, !runningPqReport else {
            return
        }

        runningPqReport = true
        defer { runningPqReport = false }

        let result = await ProcessRunner.run(
            executable: Config.patchEngineBinary,
            arguments: ["pq-report", "--force"],
            timeout: 300,
            environment: engineEnvironment
        )

        switch result {
        case .success:
            loadPqReport()
            actionMessage = "pq-doctor scan finished."
        case .failure(let failure):
            error = failure.message
        }
    }

    func runPqAttest() async {
        guard !isPreview, !runningPqAttest else {
            return
        }

        runningPqAttest = true
        defer { runningPqAttest = false }

        let result = await ProcessRunner.run(
            executable: Config.patchEngineBinary,
            arguments: ["pq-attest"],
            timeout: 300,
            environment: engineEnvironment
        )

        switch result {
        case .success:
            actionMessage = "pq-doctor attestation uploaded."
        case .failure(let failure):
            error = failure.message
        }
    }

    private func loadPqReport() {
        let url = Config.supportDirectory.appendingPathComponent("pq-report.json")

        guard let data = try? Data(contentsOf: url) else {
            pqReport = nil
            return
        }

        pqReport = try? JSONDecoder().decode(PqReport.self, from: data)
    }

    private func friendlyMessage(_ failure: ProcessRunnerError) -> String {
        switch failure {
        case .cannotRun:
            return "hammer-control was not found at \(Config.patchEngineBinary). Choose the binary in Settings."
        default:
            return failure.message
        }
    }
}

struct EnterpriseRelease: Decodable, Identifiable, Sendable {
    let version: String
    let sha256: String?
    let size: Int?
    let notes: String?
    let releaseURL: String?

    var id: String { version }

    enum CodingKeys: String, CodingKey {
        case version
        case sha256
        case size
        case notes
        case releaseURL = "release_url"
    }
}

private struct EnrollmentClaimResponse: Decodable {
    let organization: Enrollment.Organization
    let user: Enrollment.User?
    let environment: Enrollment.Environment
    let controlPlaneURL: String
    let dashboardURL: String?
    let ingestToken: String
    let catalogURL: String?
    let catalogPQPublicKey: String?
    let license: EnterpriseLicense
    let checkIntervalHours: Int
    let reportIntervalMinutes: Int?
    let pqReportIntervalMinutes: Int?

    enum CodingKeys: String, CodingKey {
        case organization
        case user
        case environment
        case controlPlaneURL = "control_plane_url"
        case dashboardURL = "dashboard_url"
        case ingestToken = "ingest_token"
        case catalogURL = "catalog_url"
        case catalogPQPublicKey = "catalog_pq_public_key"
        case license
        case checkIntervalHours = "report_interval_hours"
        case reportIntervalMinutes = "report_interval_minutes"
        case pqReportIntervalMinutes = "pq_report_interval_minutes"
    }
}

private struct EnrollmentClaimError: LocalizedError {
    let message: String

    var errorDescription: String? {
        message
    }
}
