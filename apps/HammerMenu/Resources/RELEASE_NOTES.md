# Hammer Control 0.4.1

### Added

- The agent executes approved fleet actions after a report. A Hammer Control update downloads the signed Enterprise package from the control plane, verifies its SHA-256 and installs it, then reports the result. Health checks report success; cleanup and uninstall report that the agent does not support them yet.

### Fixed

- The package build gives notarization a 30-minute timeout and logs the commands around it, so a stuck notarization fails with a useful log instead of hanging.
