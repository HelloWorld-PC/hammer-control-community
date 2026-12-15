# Hammer Control 0.3.8

### Added

- Native Posture panel in both editions. It shows the installed and target macOS, FileVault, firewall and SIP, with direct links to the macOS settings and a Check now action.
- Hourly pq-doctor reports owned by the package. Community keeps a local report; Enterprise pushes the signed report to the control plane.
- Enterprise in-app toasts and system notifications for checks, Enterprise downloads and update runs.
- MacBook handoff link. An administrator creates a single-use setup link; the Mac user installs and enrolls without a Hammer Control account.
- Devices can be filtered by posture issue, and each device timeline records posture changes such as Firewall Fail to Pass.
- The OS current posture card shows the latest target macOS and the distribution of installed versions.

### Changed

- Add a MacBook explains the download path for members and the handoff path for administrators.
- Jamf Now setup now follows Open Enrollment and Automated Device Enrollment instead of a CSV import.
