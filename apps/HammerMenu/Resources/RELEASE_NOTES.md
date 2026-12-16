# Hammer Control 0.4.8

### Fixed

- In-app Enterprise updates can read the package version again. The updater was creating the expand folder before `pkgutil`, which made `pkgutil` fail with "File exists."
- The organization name in the enrollment file refreshes from the signed license after a workspace rename.
- The Utilities storage card shows occupied, reclaimable and free as a stacked bar with GB and percentages.
