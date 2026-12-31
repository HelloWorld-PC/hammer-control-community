---
title: Catalog format
description: "Every field in a hammer-control catalog entry, the version sources and the installed-version probes."
---

The catalog is a directory with one TOML file per app, for example `catalog/slack.toml`. The engine compiles the directory into one JSON manifest and signs it with ML-DSA-65. A release build refuses an unsigned or tampered manifest.

## Example

```toml
id = "slack"
name = "Slack"
bundle_id = "com.tinyspeck.slackmacgap"
install_path = "/Applications/Slack.app"
installer_type = "pkg"
expected_team_id = "BQR82RBBHL"
blocking_processes = ["Slack"]
min_os = "15.0"

[download_url]
universal = "https://slack.com/api/desktop.latestRelease?redirect=1&variant=pkg&arch=universal"

[version_source]
type = "vendor_json"
url = "https://slack.com/api/desktop.latestRelease?arch=universal&variant=pkg"
json_pointer = "/version"
```

## Fields

| Field | Required | Meaning |
| --- | --- | --- |
| `id` | yes | Stable identifier, unique in the catalog |
| `name` | yes | Display name |
| `bundle_id` | yes | The app's bundle identifier |
| `install_path` | yes | Absolute path to the `.app` under `/Applications`, or a CLI/system package path under `/Library`, `/usr`, or `/opt`; must not contain `..` |
| `installer_type` | yes, unless `managed_by` | One of `dmg`, `pkg`, `zip`, `pkg_in_dmg`, `tar_gz`, `tar`, `pkg_in_zip`, `app_in_dmg_in_zip`, `pkg_in_dmg_in_zip`; defaults to `pkg` |
| `install_mode` | no | `install` (default) or `update_only`; see [Update-only entries](#update-only-entries) |
| `managed_by` | no | `mdm`, `app_store` or `softwareupdate`; the engine never installs or updates it |
| `expected_team_id` | yes, unless `managed_by` | Apple Team ID the app must be signed with |
| `installed_version_key` | no | `short` (default), `bundle`, `node`, `python` or `java`; see [Installed version](#installed-version) |
| `sha256` | no | Legacy single SHA-256 of the downloaded file, 64 hex characters |
| `sha256_arm64` | no | SHA-256 for the arm64 artifact |
| `sha256_x86_64` | no | SHA-256 for the x86_64 artifact |
| `sha256_universal` | no | SHA-256 for the universal artifact |
| `blocking_processes` | no | Process names that must be quit before installing |
| `min_os` | no | Minimum macOS version, for example `15.0` |
| `vendor` | no | Human-readable publisher, independent of the signing team |
| `homepage_url` | no | Product page |
| `support_url` | no | Vendor support page |
| `release_notes_url` | no | Release notes or changelog |
| `logo_url` | no | HTTPS URL for the app's catalog logo |
| `logo_sha256` | no | SHA-256 of the logo bytes, 64 hex characters |
| `category` | no | One of `browser`, `developer_tool`, `security_agent`, `remote_access`, `communication`, `productivity` or `utility` |
| `tags` | no | Free-form labels used by the control plane |
| `channel` | no | Release line such as `stable`, `beta`, `esr` or `lts` |
| `self_updating` | no | The vendor ships its own updater; the engine reports rather than fights it |
| `pkg_receipt_id` | no | Package receipt identifier for install detection |
| `requires_restart` | no | The app or pkg needs a restart before it is fully active |
| `relaunch_apps` | no | Apps to reopen after an update that closed them |
| `published_at` | no | Vendor release date, `YYYY-MM-DD` |
| `last_verified_at` | no | Last date the catalog job confirmed the entry, `YYYY-MM-DD` |
| `eol_date` | no | End-of-support date, `YYYY-MM-DD` |
| `download_url` | yes, unless `managed_by` | At least one of `arm64`, `x86_64`, `universal` |
| `version_source` | yes, unless `managed_by` | Where the latest version comes from |

`dmg`, `zip`, `tar_gz`, generic `tar` (gzip, bzip2 or xz) and `app_in_dmg_in_zip` installers work in user mode and copy into `~/Applications`. User mode only maps `install_path` values under `/Applications/`, and fails closed if `HOME` is unset. `pkg`, `pkg_in_dmg`, `pkg_in_zip` and `pkg_in_dmg_in_zip` install through the root helper; the helper copies the verified artifact into its root-owned staging path and re-verifies it there. When `sha256` is set, a download that does not match is refused.

:::note[`min_os` is enforced]
`check`, `plan` and `run` compare `min_os` with the current macOS version. An app that requires a newer macOS is reported as `unsupported OS` and is never downloaded or installed.
:::

## Update-only entries

Some apps are allowed only where they are already installed: Office, OneDrive, Docker Desktop and licensed tools. Set:

```toml
install_mode = "update_only"
```

The default is `install`.

| Command | Behaviour for an absent update-only app |
| --- | --- |
| `check` | Reports `not installed (update only)` instead of a plain missing app |
| `check --json` | Includes `"install_mode": "update_only"`; the summary counts it in `update_only_not_installed` instead of `not_installed` |
| `plan` | Shows `skip: update only, not installed`; the entry never becomes an install action |
| `run` | Prints that it is skipping the app and never downloads it |
| `install <app>` | Refuses with a clear error instead of installing |

When the app **is** installed, an out-of-date version updates normally, and `plan --json` reports `"install_mode": "update_only"` either way. An unknown value fails `catalog build` rather than silently defaulting.

This is catalog data, not an MDM replacement: Jamf or another MDM still decides which Macs may have the app at all.

## Managed elsewhere

Some apps are owned by another manager and must never be installed or updated by hammer-control:

```toml
managed_by = "app_store"   # or "mdm", "softwareupdate" or "creative_cloud"
```

A managed entry can omit `version_source`, `download_url`, `installer_type` and `expected_team_id`:

```toml
id = "pages"
name = "Pages"
bundle_id = "com.apple.iWork.Pages"
install_path = "/Applications/Pages.app"
managed_by = "app_store"
```

| Command | Behaviour |
| --- | --- |
| `check` | Reports `managed elsewhere` with the manager; no vendor request is made |
| `check --json` | Adds `"managed_by": "app_store"` and the `managed_elsewhere` summary count |
| `plan` | Shows `managed elsewhere: app_store`; never an install action |
| `run` | Prints the skip and never downloads or installs |
| `install <app>` | Refuses with a clear manager error |
| `status --json` | Lists it under `managed_apps`, not `pending_updates` |

The engine will never install App Store/VPP apps, Adobe Creative Cloud apps, Safari extensions, system extensions or licensed software that needs MDM approval. `creative_cloud` entries carry the app identity for policy mapping while Adobe’s daemon owns install and update. An unknown `managed_by` value fails `catalog build` rather than silently becoming unmanaged.

## Logos

The reference catalog ships one 256x256 PNG per id under `catalog/logos/`.
The tiles are the real app icons extracted from the vendor installers; runtime
tools without an app bundle use the vendor's official logo. A generated
monogram is only a fallback when no official icon is reachable.

Entries pin both the location and the bytes:

```toml
logo_url = "https://raw.githubusercontent.com/HelloWorld-PC/hammer-control-community/main/catalog/logos/slack.png"
logo_sha256 = "…64 hex…"
```

`logo_url` is covered by the catalog signature, so a client knows the URL came
from the catalog publisher. The signature does not protect the remote bytes;
`logo_sha256` does. A client should verify the hash after download and fall back
to the installed app icon or a neutral placeholder on mismatch.

For installed apps, prefer `NSWorkspace.shared.icon(forFile:)`. The catalog logo
is for browse views, apps that are not installed, and UIs that cannot ask
Launch Services.

Logo fields are presentation metadata. The refresh gate treats `logo_url` and
`logo_sha256` as review-only, and the nightly URL refresh never changes them.

## Integrity and maintenance

Per-architecture hashes fix a real bug: one `sha256` was being checked against
whichever architecture the engine downloaded. The engine selects the digest in
this order:

1. `sha256_arm64` or `sha256_x86_64` for the chosen URL,
2. `sha256_universal`,
3. the legacy `sha256`.

`sha256` keeps working for old entries and old agents. A new entry should use
the per-architecture fields when the vendor publishes separate artifacts.

The fields are additive. The catalog has no `deny_unknown_fields`, so an old
agent deserializes a new entry, ignores the new fields and still verifies the
legacy hash if one is present.

`published_at`, `last_verified_at` and `eol_date` are calendar dates in
`YYYY-MM-DD` form. `last_verified_at` is written by the nightly refresh after
`hammer-control check` resolves the entry successfully. It is not a claim that the
URL was downloaded, only that the version source and catalog metadata were
resolved that day.

## Download URLs

`download_url` is a table:

```toml
[download_url]
arm64 = "https://example.com/App-arm64.dmg"
x86_64 = "https://example.com/App-x64.dmg"
universal = "https://example.com/App-universal.dmg"
```

Use `universal` when one file covers both architectures. The engine prefers an exact architecture match and falls back to `universal`.

When a vendor download requires a request header, add a `[download_headers]` table. Header names and values are validated by the catalog loader:

```toml
[download_headers]
Referer = "https://www.jamovi.org/download.html"
```

Google Drive and Gemini use the Omaha update endpoint with an arm64/macOS 26 request body. Drive is universal, so that version applies across the fleet. Gemini is Apple-silicon-only and intentionally has no `x86_64` URL.

## Installed version

By default the engine reads `CFBundleShortVersionString` from `Contents/Info.plist` and falls back to `CFBundleVersion` only when the short version is missing. The `version_source` must resolve the same numbering scheme, normally the short version; mixing a short version with a build number can make an app look permanently up to date.

Brave is the exception. Its installed `CFBundleShortVersionString` is Chromium-style `158.1.100.62`, while the appcast's `shortVersionString` is Brave-style `1.100.62.0`. Its `CFBundleVersion` (`200.62`) does match the appcast `sparkle:version`, so the entry sets:

```toml
installed_version_key = "bundle"

[version_source]
type = "sparkle_feed"
url = "https://updates.bravesoftware.com/sparkle/Brave-Browser/stable-arm64/appcast.xml"
prefer_build_version = true
```

### Python and Node

The python.org and nodejs.org pkg layouts are not app bundles, so their entries use command probes:

```toml
# Python 3.14, installed side by side under the framework
install_path = "/Library/Frameworks/Python.framework/Versions/3.14/Resources/Python.app"
installed_version_key = "python"
```

`python` runs the framework's `Versions/3.x/bin/python3 --version` and falls back to the `Python.app` plist. `node` runs `/usr/local/bin/node --version` and accepts the `v` prefix:

```toml
install_path = "/usr/local"
installed_version_key = "node"
```

These entries are pkg-only. In `--user-mode` they are reported as needing the helper; their installed versions are not mapped into the home directory. The probes only inspect the catalog-managed paths: a Homebrew Python or an nvm Node is a different install and is reported as not installed, not overwritten. The root helper never executes these binaries while reporting an install; the command probes run only in the engine-user context.

### Java

Java 25 LTS uses Eclipse Temurin. The Adoptium installer endpoint always points at the current 25.0.x pkg, so no version is pinned:

```toml
install_path = "/Library/Java/JavaVirtualMachines/temurin-25.jdk"
installed_version_key = "java"
expected_team_id = "JCDTMS22B4"

[download_url]
arm64 = "https://api.adoptium.net/v3/installer/latest/25/ga/mac/aarch64/jdk/hotspot/normal/eclipse"
x86_64 = "https://api.adoptium.net/v3/installer/latest/25/ga/mac/x64/jdk/hotspot/normal/eclipse"

[version_source]
type = "redirect_header"
url = "https://api.adoptium.net/v3/installer/latest/25/ga/mac/aarch64/jdk/hotspot/normal/eclipse"
header = "location"
```

The `java` probe reads `Contents/Home/release` (`JAVA_VERSION`), falling back to the `.jdk` plist. The pkg must be signed by the Eclipse Foundation.

### Java 8

Java 8 reports `1.8.0_514`, while Adoptium publishes `8.0.514`. Use the `java8` probe and a `leading_version` source:

```toml
install_path = "/Library/Java/JavaVirtualMachines/temurin-8.jdk"
installed_version_key = "java8"
expected_team_id = "JCDTMS22B4"

[version_source]
type = "vendor_json"
url = "https://api.adoptium.net/v3/assets/latest/8/hotspot?os=mac&image_type=jdk&vendor=eclipse&architecture=x64"
json_pointer = "/0/version/semver"
leading_version = true
```

`java8` normalises `1.8.0_514` to `8.0.514` before comparison.

### Command probes

Tools without an app bundle can use a command probe:

```toml
install_path = "/usr/local"
installed_version_key = "command"
version_command = ["/usr/local/bin/aws", "--version"]
```

The engine runs the command as the signed-in user, reads the first dotted version from stdout or stderr, and never runs it as root. The helper does not execute command probes during install.

Safari is intentionally not in the catalog; it updates with macOS. Mac App Store apps and Apple system apps are out of scope.

## Version sources

`version_source` is a tagged table. The `type` key picks the source.

### `vendor_json`

Fetch JSON and read a string or number at an RFC 6901 JSON Pointer. An empty pointer means the document root.

```toml
[version_source]
type = "vendor_json"
url = "https://example.com/releases.json"
json_pointer = "/current/version"
```

When the same JSON response also contains an absolute download URL, set `download_url_pointer` to its JSON Pointer. The nightly refresh follows that URL, updates `download_url`, and hashes the new artifact when the URL changes:

```toml
[version_source]
type = "vendor_json"
url = "https://example.com/releases.json"
json_pointer = "/current/version"
download_url_pointer = "/current/download_url"
```

If the download URL is a predictable path based on the version value, use `download_url_template` instead. The raw value at `json_pointer` (before `leading_version` extraction) replaces `{version}`:

```toml
[version_source]
type = "vendor_json"
url = "https://example.com/releases.json"
json_pointer = "/current/version"
download_url_template = "https://example.com/downloads/App-{version}.dmg"
```

When an app has separate URLs per architecture, use `download_url_templates` (a map keyed by `arm64`, `x86_64` or `universal`) and, if each architecture reads a different JSON field, `download_url_pointers`. Both maps are followed by the nightly refresh:

```toml
[version_source]
type = "vendor_json"
url = "https://example.com/releases.json"
json_pointer = "/current/version"
download_url_pointers = { arm64 = "/current/arm_url", x86_64 = "/current/x64_url" }
download_url_templates = { arm64 = "https://example.com/arm/App-{version}.dmg", x86_64 = "https://example.com/x64/App-{version}.dmg" }
```

Some vendors publish a build or channel suffix, such as `9.6.0,46406` or `4.42,2026-12`. Set `leading_version = true` to compare only the first dotted version:

```toml
[version_source]
type = "vendor_json"
url = "https://formulae.brew.sh/api/cask/cyberduck.json"
json_pointer = "/version"
leading_version = true
```

### `sparkle_feed`

Read a Sparkle appcast. By default it uses `shortVersionString`; set `prefer_build_version = true` to use `sparkle:version`. Set `use_enclosure_url = true` to have the nightly refresh follow the latest item's enclosure URL and update the artifact SHA-256 when the download changes.

```toml
[version_source]
type = "sparkle_feed"
url = "https://example.com/appcast.xml"
prefer_build_version = false
use_enclosure_url = true
```

### `redirect_header`

Follow a redirect and read a header, typically `location`, then extract the version from the final URL.

```toml
[version_source]
type = "redirect_header"
url = "https://example.com/latest/download"
header = "location"
```

### `regex`

Fetch a text or HTML page and extract the version with a regular expression capture group. `group` defaults to `1`; the pattern is validated when the catalog loads.

```toml
[version_source]
type = "regex"
url = "https://example.com/products/widget/version-history"
pattern = "(?s)<section id=\"info\".*?<strong>\\s*([0-9]+(?:\\.[0-9]+)+)"
group = 1
```

Use it when a vendor only publishes its version in an HTML page or a plain-text endpoint.

Add `download_url_template` with a `{version}` placeholder when the download URL is versioned; the nightly refresh then updates the URL and SHA-256 whenever the captured version changes. Use `download_url_templates` for per-architecture URLs:

```toml
download_url_template = "https://example.com/download/App-{version}.dmg"
# or
download_url_templates = { arm64 = "https://example.com/App-{version}-arm64.dmg", x86_64 = "https://example.com/App-{version}-x64.dmg" }
```

### `fixed_url`

Pin a URL and read the version from the file name or an embedded value. Useful for a vendor that publishes a stable URL but no version endpoint.

```toml
[version_source]
type = "fixed_url"
url = "https://example.com/App-1.2.3.dmg"
```

## Validation

`catalog build` validates each entry before signing:

- required fields are present,
- `install_path` is absolute and contains no `..`,
- `download_url` has at least one architecture,
- `expected_team_id` is non-empty,
- ids are unique,
- `sha256`, when set, is 64 hex characters.

The same checks run when a manifest is loaded, so a signed but invalid manifest is refused.

## Next

- [Catalog signing](/guides/signing/) to sign after editing.
- [Catalog trust](/concepts/catalog-trust/) for the trust model.
- [Catalog refresh](/guides/catalog-refresh/) for the moving targets.
