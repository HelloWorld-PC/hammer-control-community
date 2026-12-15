# Hammer Control 0.4.2

### Added

- Utilities in both editions: light and deep cleanup with a reclaimable projection, large files, device health, an uninstaller and startup items.
- The agent executes approved fleet actions after a report. A Hammer Control update downloads the signed Enterprise package from the control plane, verifies its SHA-256 and installs it, then reports the result.

### Fixed

- The release package is now built unsigned and signed with `productsign`. `productbuild --sign` could wait forever for keychain access on the release runner. This fixes the stuck package builds.
