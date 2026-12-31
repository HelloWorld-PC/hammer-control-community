# Catalog logos

One 256×256 PNG per catalog id: `catalog/logos/<id>.png`.

- **Format:** PNG-24 with alpha, sRGB.
- **Canvas:** 256×256, square, transparent outside the rounded tile.
- **Padding:** center the artwork in a 204×204 rounded tile with a 26px transparent margin so it matches macOS app icons and `NSWorkspace` output.
- **Color:** RGBA PNG (8-bit) so the transparent corners and margins survive.
- **Use:** catalog/browse views and apps that are not installed.
- **Installed apps:** prefer the real icon from `NSWorkspace`; the catalog logo is a fallback.
- **Integrity:** each TOML pins `logo_url` and `logo_sha256`. The URL is covered by the catalog signature; the hash verifies the image bytes.

## Source of the tiles

The checked-in tiles are the real app icons, extracted from the vendor
installers by `scripts/fetch_catalog_logos.py`. Runtime tools without an app
bundle use the vendor's official brand logo. `scripts/logo-sources.json`
records the source URL and the resulting hash for every tile.

A monogram from `scripts/catalog_logos.py` is only a fallback when no official
icon is reachable. It is not the default.

## Refreshing an icon

```sh
python3 scripts/fetch_catalog_logos.py --only <id> --force
python3 scripts/catalog_logos.py update-hashes
```

Then rebuild and re-sign the catalog. The icon is vendor artwork; use it for
identification and record the source in the PR.

## Verify

```sh
python3 scripts/catalog_logos.py verify
```
