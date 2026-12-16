# Catalog coverage boundaries

The signed catalog aims to cover the apps a Mac fleet actually manages from the
Jamf App Catalog and the Homebrew install-popularity lists. Every entry is
verified against the real signed app: bundle ID, Team ID, install path, icon and
artifact digest.

## Entry modes

| Mode | Meaning |
| --- | --- |
| `install` | Installed when absent, updated when present. |
| `update_only` | Updated only where already installed (licensed or subscription apps). |
| `managed_by = "app_store"` | App Store/VPP apps. Reported, never installed. |
| `managed_by = "creative_cloud"` | Adobe CC apps. Identity is catalogued; Adobe's daemon owns install/update. |
| `managed_by = "mdm"` / `"softwareupdate"` | Owned by MDM or macOS updates. |

## What is intentionally excluded

| Reason | Examples |
| --- | --- |
| Unsupported archive: `tbz`, `tar.gz`, `tar.xz`, raw gzip | ImageOptim, TextMate, mpv, Vivaldi, Conductor |
| Version is `latest` with no stable source | JDownloader, Autodesk Fusion |
| Ad-hoc or unsigned build (no Team ID to verify) | LibreCAD, TomatoBar, Flameshot, CopyQ, MakeMKV, TeXstudio, YouTube Music Desktop, XLD, qView, KLayout, OpenLP |
| Installer-only download, no `.app` bundle | Logi Options+, LogiTune, TeamViewer Host, BlockBlock, DingTalk, Studio 3T |
| Dead or blocked vendor URL/CDN | QQ, NoMachine, Snipaste, Baidu NetDisk, OpenPencil, Happ |
| No cask or public feed | Jamf Connect Login, Self Service+, Sync, Status, Zscaler, EndNote, iMCP, Topit, NotchNook, CodeIsland, Codiff |
| Component, not an app | Safari extensions, Adobe Creative Cloud desktop (needs installer-script support) |

## Adding an app

1. Prefer an Installomator label or Homebrew cask for the download URL and version feed.
2. Download the real artifact and read `CFBundleIdentifier` and the signing Team ID.
3. Use `scripts/fetch_catalog_logos.py --only <id> --force` to extract the official icon and fill bundle/Team IDs.
4. Pin the artifact digest with `scripts/hash_catalog_artifacts.py --only <id>`.
5. Run `cargo run -p hammer-control -- catalog lint catalog`, `catalog logos verify`, and the catalog entry test.
6. Rebuild and sign `catalog/catalog.json` with the dev PQ key.

Anything that cannot pass steps 2–4 stays out of the catalog rather than shipping
an unverifiable entry.
