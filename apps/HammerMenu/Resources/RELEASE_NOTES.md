# Hammer Control 0.4.4

### Fixed

- The updater reads the version from a product archive's `Distribution` file and falls back to the nested component package. The Enterprise package has no top-level `PackageInfo`, so the version check failed and the update stopped with a generic error.
