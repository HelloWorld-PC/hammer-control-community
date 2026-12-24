#!/usr/bin/env python3
"""Refresh the catalog entries whose vendors publish moving targets.

The daily job also verifies every entry through ``hammer-control check`` and
records a freshness stamp. Only entries that changed, or whose stamp is older
than a week, are rewritten, so a quiet night does not produce a 128-file PR.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from datetime import date, datetime, timezone
from email.utils import parsedate_to_datetime
from pathlib import Path

from installomator_coverage import download_urls_for, parse_toml

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "catalog"
USER_AGENT = "hammer-control-catalog-refresh/1.0"
STAMP_AFTER_DAYS = 7
STALE_AFTER_DAYS = 14


def request_headers(url: str) -> dict[str, str]:
    headers = {"User-Agent": USER_AGENT}
    token = os.environ.get("GITHUB_TOKEN")
    if token and urllib.parse.urlsplit(url).hostname == "api.github.com":
        headers["Authorization"] = f"Bearer {token}"
    return headers


def fetch(url: str) -> str:
    request = urllib.request.Request(url, headers=request_headers(url))
    with urllib.request.urlopen(request, timeout=60) as response:
        return response.read().decode("utf-8")


def fetch_json(url: str):
    return json.loads(fetch(url))


def escaped(value: str) -> str:
    return value.replace("\\", "\\\\").replace('"', '\\"')


def set_value(text: str, section: str, key: str, value: str) -> str:
    lines = text.splitlines()
    current = None
    pattern = re.compile(rf'^(\s*{re.escape(key)}\s*=\s*").*("\s*)$')

    for index, line in enumerate(lines):
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            current = stripped[1:-1]
            continue
        if current != section:
            continue
        match = pattern.match(line)
        if match:
            lines[index] = f"{match.group(1)}{escaped(value)}{match.group(2)}"
            return "\n".join(lines) + "\n"

    raise SystemExit(f"could not find [{section}] {key} in catalog entry")


def set_top_level(text: str, key: str, value: str) -> str:
    """Set a top-level key, inserting it before the first table if needed."""
    lines = text.splitlines()
    pattern = re.compile(rf'^(\s*{re.escape(key)}\s*=\s*").*("\s*)$')
    first_section = None

    for index, line in enumerate(lines):
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            first_section = index
            break
        match = pattern.match(line)
        if match:
            lines[index] = f"{match.group(1)}{escaped(value)}{match.group(2)}"
            return "\n".join(lines) + "\n"

    new_line = f'{key} = "{escaped(value)}"'
    if first_section is None:
        lines.append(new_line)
    else:
        lines.insert(first_section, new_line)
    return "\n".join(lines) + "\n"


def update(path: Path, section: str, key: str, value: str) -> bool:
    text = path.read_text()
    updated = set_value(text, section, key, value)
    if updated == text:
        return False
    path.write_text(updated)
    return True


def update_top_level(path: Path, key: str, value: str) -> bool:
    text = path.read_text()
    updated = set_top_level(text, key, value)
    if updated == text:
        return False
    path.write_text(updated)
    return True


def exists(url: str) -> bool:
    request = urllib.request.Request(
        url, method="HEAD", headers=request_headers(url)
    )
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return response.status == 200
    except Exception:
        return False


def load_check_report(path: Path | None) -> dict[str, dict]:
    if path is None:
        return {}
    try:
        data = json.loads(path.read_text())
    except (OSError, json.JSONDecodeError) as error:
        raise SystemExit(f"could not read check report {path}: {error}")
    return {
        str(row.get("app_id")): row
        for row in data.get("apps", [])
        if row.get("app_id")
    }


def parse_day(value: str) -> date:
    return datetime.strptime(value, "%Y-%m-%d").date()


def age_days(value: str | None, today: date) -> int | None:
    if not value:
        return None
    try:
        return (today - parse_day(value)).days
    except ValueError:
        return None


def valid_sha256(value: object) -> bool:
    return (
        isinstance(value, str)
        and len(value) == 64
        and all(character in "0123456789abcdefABCDEF" for character in value)
    )


def hash_value(value: object) -> str | None:
    if valid_sha256(value):
        return str(value)
    if isinstance(value, dict):
        for key in ("arm64", "universal", "x86_64"):
            candidate = value.get(key)
            if valid_sha256(candidate):
                return str(candidate)
        for candidate in value.values():
            if valid_sha256(candidate):
                return str(candidate)
    return None


def cask_hash_for(cask: dict, url: str) -> str | None:
    if cask.get("url") == url:
        digest = hash_value(cask.get("sha256"))
        if digest:
            return digest
    for variation in (cask.get("variations") or {}).values():
        if not isinstance(variation, dict) or variation.get("url") != url:
            continue
        digest = hash_value(variation.get("sha256"))
        if digest:
            return digest
    return None


def update_hashes(path: Path, cask: dict) -> int:
    data = parse_toml(path.read_text())
    urls = data.get("download_url") or {}
    changed = 0
    for architecture in ("arm64", "x86_64", "universal"):
        url = urls.get(architecture)
        if not url:
            continue
        digest = cask_hash_for(cask, str(url))
        if digest:
            changed += update_top_level(path, f"sha256_{architecture}", digest)
    return changed


def refresh_python() -> int:
    index = fetch("https://www.python.org/ftp/python/")
    versions = sorted(
        set(re.findall(r'href="(3\.(?:14|15)\.\d+)/"', index)),
        key=lambda value: tuple(int(part) for part in value.split(".")),
        reverse=True,
    )
    latest: dict[str, tuple[str, str]] = {}
    for version in versions:
        minor = version.split(".")[1]
        if minor in latest:
            continue
        url = f"https://www.python.org/ftp/python/{version}/python-{version}-macos11.pkg"
        if not exists(url):
            continue
        latest[minor] = (version, url)

    if not latest:
        raise SystemExit("no python 3.14/3.15 release with a macos11 pkg found")

    changed = 0
    for minor, (version, url) in sorted(latest.items(), key=lambda item: int(item[0])):
        path = CATALOG / f"python-3.{minor}.toml"
        if not path.exists():
            continue
        # fixed_url entries pin both the artifact and the version source.
        changed += update(path, "download_url", "universal", url)
        changed += update(path, "version_source", "url", url)
        print(f"python 3.{minor}: {version}")
    return changed


def refresh_node() -> int:
    index = fetch_json("https://nodejs.org/dist/index.json")
    lts = next((entry for entry in index if entry.get("lts")), None)
    if not lts:
        raise SystemExit("node index has no LTS entry")
    version = lts["version"].lstrip("v")
    url = f"https://nodejs.org/dist/v{version}/node-v{version}.pkg"
    if not exists(url):
        raise SystemExit(f"latest node LTS has no pkg: {url}")
    # fixed_url entries pin both the artifact and the version source.
    changed = update(CATALOG / "node-lts.toml", "download_url", "universal", url)
    changed += update(CATALOG / "node-lts.toml", "version_source", "url", url)
    print(f"node: {version}")
    return changed


def refresh_cursor() -> int:
    data = fetch_json(
        "https://cursor.com/api/download?platform=darwin-universal&releaseTrack=latest"
    )
    version = data.get("version")
    url = data.get("downloadUrl")
    if not version or not url:
        raise SystemExit("cursor API did not return version/downloadUrl")
    changed = update(CATALOG / "cursor.toml", "download_url", "universal", url)
    print(f"cursor: {version}")
    return changed


def refresh_sublime() -> int:
    data = fetch_json("https://www.sublimetext.com/updates/4/stable_update_check")
    build = data.get("latest_version")
    if not build:
        raise SystemExit("sublime update check has no latest_version")
    url = f"https://download.sublimetext.com/sublime_text_build_{build}_mac.zip"
    if not exists(url):
        raise SystemExit(f"sublime build has no mac zip: {url}")
    print(f"sublime: {build}")
    return update(CATALOG / "sublime-text.toml", "download_url", "universal", url)


def refresh_drawio() -> int:
    data = fetch_json("https://api.github.com/repos/jgraph/drawio-desktop/releases/latest")
    version = str(data.get("tag_name") or "").removeprefix("v")
    if not version:
        raise SystemExit("draw.io release has no tag")
    url = (
        "https://github.com/jgraph/drawio-desktop/releases/download/"
        f"v{version}/draw.io-universal-{version}.dmg"
    )
    if not exists(url):
        raise SystemExit(f"draw.io release has no universal dmg: {url}")
    print(f"draw.io: {version}")
    changed = update(CATALOG / "draw.io.toml", "download_url", "universal", url)
    published = str(data.get("published_at") or "")[:10]
    if published:
        changed += update_top_level(CATALOG / "draw.io.toml", "published_at", published)
    return changed


def refresh_rune() -> int:
    data = fetch_json("https://api.github.com/repos/unstablebuild/rune/releases/latest")
    version = str(data.get("tag_name") or "").removeprefix("v")
    if not version:
        raise SystemExit("rune release has no tag")
    path = CATALOG / "rune.toml"
    changed = 0
    for arch in ("arm64", "x86_64"):
        asset_arch = "amd64" if arch == "x86_64" else arch
        url = (
            "https://github.com/unstablebuild/rune/releases/download/"
            f"v{version}/Rune-v{version}-darwin-{asset_arch}.dmg"
        )
        if not exists(url):
            raise SystemExit(f"rune release has no {arch} dmg: {url}")
        manifest = fetch_json(
            "https://github.com/unstablebuild/rune/releases/download/"
            f"v{version}/manifest-darwin-{asset_arch}.json"
        )
        digest = str(manifest.get("sha256") or "")
        if not valid_sha256(digest):
            raise SystemExit(f"rune manifest has no sha256 for {arch}")
        changed += update(path, "download_url", arch, url)
        changed += update_top_level(path, f"sha256_{arch}", digest)
    published = str(data.get("published_at") or "")[:10]
    if published:
        changed += update_top_level(path, "published_at", published)
    print(f"rune: {version}")
    return changed


GITHUB_RELEASE_RE = re.compile(
    r"^https://api\.github\.com/repos/([^/]+)/([^/]+)/releases/latest$"
)
GITHUB_ARCH_TOKENS = {
    "universal": ("universal",),
    "arm64": ("arm64", "aarch64", "arm", "arm-"),
    "x86_64": ("x86_64", "x64", "amd64", "x86-64", "intel"),
}


def github_asset_digest(asset: dict) -> str | None:
    digest = str(asset.get("digest") or "")
    if digest.startswith("sha256:"):
        value = digest.split(":", 1)[1]
        if valid_sha256(value):
            return value
    return None


def pick_github_asset(
    assets: list[dict],
    arch: str,
    old_url: str,
    old_tag: str,
    new_tag: str,
) -> dict | None:
    old_name = old_url.rsplit("/", 1)[-1]
    by_name = {
        str(asset.get("name")): asset
        for asset in assets
        if isinstance(asset.get("name"), str)
    }
    old_version = old_tag.lstrip("v")
    new_version = new_tag.lstrip("v")
    candidates = []
    for old_token, new_token in (
        (old_tag, new_tag),
        (old_version, new_version),
        (old_version.replace(".", "-"), new_version.replace(".", "-")),
        (old_tag.replace("_", "."), new_tag.replace("_", ".")),
        (old_tag.replace("_", "-"), new_tag.replace("_", "-")),
    ):
        if old_token and old_token in old_name:
            candidates.append(old_name.replace(old_token, new_token))
    candidates.append(old_name)
    for candidate in candidates:
        if candidate in by_name:
            return by_name[candidate]

    extension = Path(old_name).suffix.lower()
    tokens = GITHUB_ARCH_TOKENS.get(arch, ())
    matches = []
    for asset in assets:
        name = str(asset.get("name") or "").lower()
        if extension and not name.endswith(extension):
            continue
        if any(token in name for token in tokens):
            matches.append(asset)
    if len(matches) == 1:
        return matches[0]
    extension_matches = [
        asset for asset in assets
        if extension and str(asset.get("name") or "").lower().endswith(extension)
    ]
    return extension_matches[0] if len(extension_matches) == 1 else None


def refresh_github_releases() -> int:
    changed = 0
    for path in sorted(CATALOG.glob("*.toml")):
        data = parse_toml(path.read_text())
        source = data.get("version_source") or {}
        url = str(source.get("url") or "")
        if not GITHUB_RELEASE_RE.match(url):
            continue
        try:
            release = fetch_json(url)
        except Exception as error:  # noqa: BLE001 - keep the rest moving
            print(f"failed github {path.stem}: {error}")
            continue
        tag = str(release.get("tag_name") or "")
        if not tag:
            continue
        assets = [
            asset for asset in (release.get("assets") or [])
            if isinstance(asset, dict) and isinstance(asset.get("browser_download_url"), str)
        ]
        if not assets:
            continue
        for arch, old_url in (data.get("download_url") or {}).items():
            if not isinstance(old_url, str):
                continue
            old_tag_match = re.search(r"/releases/download/([^/]+)/", old_url)
            old_tag = old_tag_match.group(1) if old_tag_match else ""
            asset = pick_github_asset(assets, arch, old_url, old_tag, tag)
            if asset is None:
                print(f"github {path.stem}: no {arch} asset in {tag}")
                continue
            new_url = str(asset["browser_download_url"])
            if new_url != old_url:
                changed += update(path, "download_url", arch, new_url)
            digest = github_asset_digest(asset)
            if digest:
                changed += update_top_level(path, f"sha256_{arch}", digest)
        published = str(release.get("published_at") or "")[:10]
        if published:
            changed += update_top_level(path, "published_at", published)
        print(f"github {path.stem}: {tag}")
    return changed


def sparkle_local_name(tag: str) -> str:
    return tag.rsplit("}", 1)[-1]


def sparkle_version_key(value: str) -> tuple[int, ...]:
    return tuple(int(part) for part in re.findall(r"\d+", value))


def sparkle_item_value(item: ET.Element, tag: str) -> str | None:
    for element in item.iter():
        if sparkle_local_name(element.tag) == tag and (element.text or "").strip():
            return (element.text or "").strip()
        for key, value in element.attrib.items():
            if sparkle_local_name(key) == tag and value.strip():
                return value.strip()
    return None


def sparkle_latest(
    xml: str, prefer_build_version: bool
) -> tuple[str, str | None, str | None]:
    """Return the newest item's version, enclosure URL and publish date."""
    root = ET.fromstring(xml)
    best: tuple[tuple[int, ...], str, str | None, str | None] | None = None
    for item in root.iter():
        if sparkle_local_name(item.tag) != "item":
            continue
        if prefer_build_version:
            version = sparkle_item_value(item, "version")
        else:
            version = sparkle_item_value(item, "shortVersionString") or sparkle_item_value(
                item, "version"
            )
        if not version:
            continue
        enclosure = None
        published = None
        for child in item.iter():
            name = sparkle_local_name(child.tag)
            if name == "enclosure" and enclosure is None:
                enclosure = child.attrib.get("url")
            elif name == "pubDate" and published is None:
                text = (child.text or "").strip()
                if text:
                    try:
                        published = parsedate_to_datetime(text).date().isoformat()
                    except (TypeError, ValueError):
                        pass
        key = sparkle_version_key(version)
        if best is None or key > best[0]:
            best = (key, version, enclosure, published)
    if best is None:
        raise ValueError("sparkle feed has no version")
    return best[1], best[2], best[3]


def download_sha256(
    url: str,
    timeout: int = 900,
    headers: dict[str, str] | None = None,
) -> str:
    request = urllib.request.Request(
        url, headers={**request_headers(url), **(headers or {})}
    )
    digest = hashlib.sha256()
    with urllib.request.urlopen(request, timeout=timeout) as response:
        content_type = response.headers.get_content_type()
        if content_type == "text/html":
            raise ValueError(f"{url} served an HTML page")
        while True:
            chunk = response.read(1024 * 1024)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest()


def refresh_sparkle_feeds(failed: set[str]) -> int:
    changed = 0
    for path in sorted(CATALOG.glob("*.toml")):
        data = parse_toml(path.read_text())
        source = data.get("version_source") or {}
        if source.get("type") != "sparkle_feed" or not source.get("use_enclosure_url"):
            continue
        app_id = str(data.get("id") or path.stem)
        url = source.get("url")
        if not isinstance(url, str) or not url:
            continue
        try:
            xml = fetch(url)
            version, enclosure, published = sparkle_latest(
                xml, bool(source.get("prefer_build_version"))
            )
        except Exception as error:  # noqa: BLE001 - report and keep going
            failed.add(app_id)
            print(f"failed sparkle {app_id}: {error}")
            continue
        if not enclosure:
            print(f"sparkle {app_id}: no enclosure in feed")
            continue
        urls = data.get("download_url") or {}
        if len(urls) != 1:
            print(f"sparkle {app_id}: expected one download_url, found {len(urls)}")
            continue
        architecture, old_url = next(iter(urls.items()))
        old_published = data.get("published_at")
        if enclosure == old_url and (not published or published == old_published):
            print(f"sparkle {app_id}: {version}")
            continue
        try:
            headers = data.get("download_headers") or {}
            digest = (
                download_sha256(enclosure, headers=headers)
                if headers
                else download_sha256(enclosure)
            )
        except Exception as error:  # noqa: BLE001 - keep the rest moving
            failed.add(app_id)
            print(f"failed sparkle download {app_id}: {error}")
            continue
        if enclosure != old_url:
            changed += update(path, "download_url", architecture, enclosure)
        changed += update_top_level(path, f"sha256_{architecture}", digest)
        print(f"sparkle {app_id}: {version} ({enclosure})")
    return changed


def json_pointer_get(document, pointer: str):
    if pointer == "":
        return document
    if not pointer.startswith("/"):
        raise ValueError(f"JSON pointer must start with '/': {pointer!r}")
    current = document
    for raw in pointer[1:].split("/"):
        token = raw.replace("~1", "/").replace("~0", "~")
        if isinstance(current, dict):
            if token not in current:
                raise KeyError(f"{pointer}: missing key {token!r}")
            current = current[token]
        elif isinstance(current, list):
            try:
                current = current[int(token)]
            except (ValueError, IndexError) as error:
                raise KeyError(f"{pointer}: bad index {token!r}") from error
        else:
            raise KeyError(f"{pointer}: cannot descend into {type(current).__name__}")
    return current


def fetch_vendor_json(source: dict):
    url = str(source.get("url") or "")
    method = str(source.get("method") or "get").lower()
    if method == "post":
        request = urllib.request.Request(
            url,
            data=str(source.get("body") or "").encode("utf-8"),
            headers={**request_headers(url), "Content-Type": "application/json"},
            method="POST",
        )
        with urllib.request.urlopen(request, timeout=60) as response:
            return json.loads(response.read().decode("utf-8"))
    return fetch_json(url)


def resolve_vendor_json_downloads(source: dict, document, urls: dict) -> dict[str, str]:
    pointer = source.get("download_url_pointer")
    pointers = source.get("download_url_pointers")
    template = source.get("download_url_template")
    templates = source.get("download_url_templates")
    json_pointer = str(source.get("json_pointer") or "")
    resolved: dict[str, str] = {}
    for arch in urls:
        arch_pointer = None
        if isinstance(pointers, dict) and isinstance(pointers.get(arch), str):
            arch_pointer = pointers[arch]
        elif isinstance(pointer, str) and pointer and len(urls) == 1:
            arch_pointer = pointer
        arch_template = None
        if isinstance(templates, dict) and isinstance(templates.get(arch), str):
            arch_template = templates[arch]
        elif isinstance(template, str) and template and len(urls) == 1:
            arch_template = template
        if arch_pointer:
            raw = json_pointer_get(document, arch_pointer)
            if isinstance(raw, bool) or not isinstance(raw, (str, int, float)):
                raise ValueError(
                    f"download pointer {arch_pointer} is not a string or number: {raw!r}"
                )
            value = (
                arch_template.replace("{version}", str(raw))
                if arch_template
                else str(raw)
            )
        elif arch_template:
            raw = json_pointer_get(document, json_pointer)
            if isinstance(raw, bool) or not isinstance(raw, (str, int, float)):
                raise ValueError(
                    f"json_pointer value is not a string or number: {raw!r}"
                )
            value = arch_template.replace("{version}", str(raw))
        else:
            continue
        if not value.startswith("https://"):
            raise ValueError(f"{arch} download URL is not https: {value}")
        resolved[arch] = value
    return resolved


def refresh_vendor_json_downloads(failed: set[str]) -> int:
    """Follow vendor JSON download pointer and template values."""
    changed = 0
    cache: dict[tuple[str, str, str], object] = {}
    for path in sorted(CATALOG.glob("*.toml")):
        data = parse_toml(path.read_text())
        source = data.get("version_source") or {}
        if source.get("type") != "vendor_json":
            continue
        has_rules = any(
            source.get(key)
            for key in (
                "download_url_pointer",
                "download_url_template",
                "download_url_templates",
                "download_url_pointers",
            )
        )
        if not has_rules:
            continue
        app_id = str(data.get("id") or path.stem)
        urls = data.get("download_url") or {}
        if not urls:
            continue
        cache_key = (
            str(source.get("url") or ""),
            str(source.get("method") or "get").lower(),
            str(source.get("body") or ""),
        )
        try:
            if cache_key not in cache:
                cache[cache_key] = fetch_vendor_json(source)
            resolved = resolve_vendor_json_downloads(source, cache[cache_key], urls)
        except Exception as error:  # noqa: BLE001 - report and keep going
            failed.add(app_id)
            print(f"failed vendor_json {app_id}: {error}")
            continue
        if not resolved:
            print(f"vendor_json {app_id}: no per-architecture download rule matched")
            continue
        for architecture, value in resolved.items():
            old_url = urls.get(architecture)
            if value == old_url:
                continue
            try:
                headers = data.get("download_headers") or {}
                digest = (
                    download_sha256(value, headers=headers)
                    if headers
                    else download_sha256(value)
                )
            except Exception as error:  # noqa: BLE001 - keep the rest moving
                failed.add(app_id)
                print(
                    f"failed vendor_json download {app_id} [{architecture}]: {error}"
                )
                continue
            changed += update(path, "download_url", architecture, value)
            changed += update_top_level(path, f"sha256_{architecture}", digest)
            print(f"vendor_json {app_id} [{architecture}]: {value}")
    return changed


def regex_capture(value: str, pattern: str, group: int = 1) -> str:
    match = re.search(pattern, value)
    if not match:
        raise ValueError(f"regex pattern {pattern!r} did not match")
    try:
        captured = match.group(group)
    except IndexError as error:
        raise ValueError(f"regex group {group} does not exist") from error
    captured = captured.strip()
    if not captured:
        raise ValueError(f"regex pattern {pattern!r} matched an empty version")
    return captured


def resolve_regex_downloads(source: dict, body: str, urls: dict) -> dict[str, str]:
    template = source.get("download_url_template")
    templates = source.get("download_url_templates")
    version = regex_capture(
        body,
        str(source.get("pattern") or ""),
        int(source.get("group") or 1),
    )
    resolved: dict[str, str] = {}
    for arch in urls:
        arch_template = None
        if isinstance(templates, dict) and isinstance(templates.get(arch), str):
            arch_template = templates[arch]
        elif isinstance(template, str) and template and len(urls) == 1:
            arch_template = template
        if not arch_template:
            continue
        value = arch_template.replace("{version}", version)
        if not value.startswith("https://"):
            raise ValueError(f"{arch} download URL is not https: {value}")
        resolved[arch] = value
    return resolved


def refresh_regex_downloads(failed: set[str]) -> int:
    """Follow regex-gated download URL templates and update digests."""
    changed = 0
    cache: dict[str, str] = {}
    for path in sorted(CATALOG.glob("*.toml")):
        data = parse_toml(path.read_text())
        source = data.get("version_source") or {}
        if source.get("type") != "regex":
            continue
        if not (source.get("download_url_template") or source.get("download_url_templates")):
            continue
        app_id = str(data.get("id") or path.stem)
        urls = data.get("download_url") or {}
        if not urls:
            continue
        source_url = str(source.get("url") or "")
        try:
            if source_url not in cache:
                cache[source_url] = fetch(source_url)
            resolved = resolve_regex_downloads(source, cache[source_url], urls)
        except Exception as error:  # noqa: BLE001 - report and keep going
            failed.add(app_id)
            print(f"failed regex {app_id}: {error}")
            continue
        if not resolved:
            print(f"regex {app_id}: no per-architecture download rule matched")
            continue
        for architecture, value in resolved.items():
            old_url = urls.get(architecture)
            if value == old_url:
                continue
            try:
                headers = data.get("download_headers") or {}
                digest = (
                    download_sha256(value, headers=headers)
                    if headers
                    else download_sha256(value)
                )
            except Exception as error:  # noqa: BLE001 - keep the rest moving
                failed.add(app_id)
                print(f"failed regex download {app_id} [{architecture}]: {error}")
                continue
            changed += update(path, "download_url", architecture, value)
            changed += update_top_level(path, f"sha256_{architecture}", digest)
            print(f"regex {app_id} [{architecture}]: {value}")
    return changed


def update_download_urls(path: Path, cask: dict) -> int:
    """Update every architecture URL the entry already has."""
    urls = download_urls_for(cask, None)
    if not urls:
        return 0
    text = path.read_text()
    changed = 0
    for key, url in urls.items():
        if re.search(rf"^\s*{key}\s*=", text, re.M):
            changed += update(path, "download_url", key, url)
    return changed


def refresh_homebrew(failed: set[str]) -> int:
    mapping = json.loads((ROOT / "scripts" / "homebrew-casks.json").read_text())
    changed = 0
    for app_id, token in sorted(mapping.items()):
        path = CATALOG / f"{app_id}.toml"
        if not path.exists():
            continue
        try:
            data = fetch_json(f"https://formulae.brew.sh/api/cask/{token}.json")
        except Exception as error:  # noqa: BLE001 - report and keep going
            failed.add(app_id)
            print(f"failed homebrew {app_id}: {error}")
            continue
        url = data.get("url")
        if isinstance(url, dict):
            url = url.get("arm64") or url.get("universal") or next(iter(url.values()), None)
        if not isinstance(url, str) or not url:
            continue
        try:
            changed += update_download_urls(path, data)
            changed += update_hashes(path, data)
        except Exception as error:  # noqa: BLE001 - report and keep going
            failed.add(app_id)
            print(f"failed homebrew {app_id}: {error}")
            continue
        print(f"homebrew {app_id}: {data.get('version')}")
    return changed


def sparkle_published_at(url: str) -> str | None:
    root = ET.fromstring(fetch(url))
    dates = []
    for value in root.iter("pubDate"):
        text = (value.text or "").strip()
        if not text:
            continue
        try:
            dates.append(parsedate_to_datetime(text).date())
        except (TypeError, ValueError):
            continue
    return max(dates).isoformat() if dates else None


def refresh_published_dates() -> int:
    """Fill published_at from Sparkle feeds; failures do not fail the app."""
    changed = 0
    for path in sorted(CATALOG.glob("*.toml")):
        data = parse_toml(path.read_text())
        source = data.get("version_source") or {}
        if source.get("type") != "sparkle_feed":
            continue
        url = source.get("url")
        if not isinstance(url, str) or not url:
            continue
        try:
            published = sparkle_published_at(url)
        except Exception as error:  # noqa: BLE001 - the check report is authoritative
            print(f"no sparkle date for {path.stem}: {error}")
            continue
        if published:
            changed += update_top_level(path, "published_at", published)
    return changed


def stamp_entries(
    check_rows: dict[str, dict],
    content_changed: set[str],
    today: date,
    failed: set[str],
) -> set[str]:
    """Stamp successful entries when they changed or the stamp is due."""
    if not check_rows:
        print("no check report; freshness stamps were not updated")
        return set()

    stamped: set[str] = set()
    for path in sorted(CATALOG.glob("*.toml")):
        data = parse_toml(path.read_text())
        app_id = str(data.get("id") or path.stem)
        if app_id in failed:
            continue
        row = check_rows.get(app_id)
        if row is None:
            continue
        if row.get("status") == "error":
            failed.add(app_id)
            continue
        existing = data.get("last_verified_at")
        days = age_days(existing, today)
        if app_id in content_changed or days is None or days > STAMP_AFTER_DAYS:
            if update_top_level(path, "last_verified_at", today.isoformat()):
                stamped.add(app_id)
    return stamped


def stale_entries(today: date) -> set[str]:
    stale: set[str] = set()
    for path in sorted(CATALOG.glob("*.toml")):
        data = parse_toml(path.read_text())
        app_id = str(data.get("id") or path.stem)
        days = age_days(data.get("last_verified_at"), today)
        if days is None or days > STALE_AFTER_DAYS:
            stale.add(app_id)
    return stale


def main(argv: list[str] | None = None) -> int:
    global CATALOG
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--catalog", type=Path, default=CATALOG)
    parser.add_argument("--check-report", type=Path)
    parser.add_argument("--summary-json", type=Path)
    parser.add_argument(
        "--today",
        help="YYYY-MM-DD used for freshness stamps (default: UTC today)",
    )
    args = parser.parse_args(argv)

    CATALOG = args.catalog
    today = parse_day(args.today) if args.today else datetime.now(timezone.utc).date()

    before = {
        path: path.read_text()
        for path in CATALOG.glob("*.toml")
    }
    failed: set[str] = set()

    refreshers = [
        ("python", refresh_python, {"python-3.14", "python-3.15"}),
        ("node", refresh_node, {"node-lts"}),
        ("cursor", refresh_cursor, {"cursor"}),
        ("sublime", refresh_sublime, {"sublime-text"}),
        ("draw.io", refresh_drawio, {"draw.io"}),
        ("rune", refresh_rune, {"rune"}),
    ]
    for name, refresher, app_ids in refreshers:
        try:
            refresher()
        except Exception as error:  # noqa: BLE001 - keep the rest of the catalog moving
            failed.update(app_ids)
            print(f"failed {name}: {error}")

    try:
        refresh_homebrew(failed)
    except Exception as error:  # noqa: BLE001 - report and keep going
        print(f"failed homebrew map: {error}")

    try:
        refresh_github_releases()
    except Exception as error:  # noqa: BLE001 - report and keep going
        print(f"failed github releases: {error}")

    try:
        refresh_sparkle_feeds(failed)
    except Exception as error:  # noqa: BLE001 - report and keep going
        print(f"failed sparkle feeds: {error}")

    try:
        refresh_vendor_json_downloads(failed)
    except Exception as error:  # noqa: BLE001 - report and keep going
        print(f"failed vendor json downloads: {error}")

    try:
        refresh_regex_downloads(failed)
    except Exception as error:  # noqa: BLE001 - report and keep going
        print(f"failed regex downloads: {error}")

    refresh_published_dates()

    content_changed = {
        path.stem
        for path, text in before.items()
        if path.exists() and path.read_text() != text
    }
    check_rows = load_check_report(args.check_report)
    stamped = stamp_entries(check_rows, content_changed, today, failed)
    stale = stale_entries(today)

    summary = {
        "today": today.isoformat(),
        "updated": sorted(content_changed),
        "verified_only": sorted(stamped - content_changed),
        "failed": sorted(failed),
        "stale": sorted(stale),
    }
    print(
        "catalog refresh: "
        f"{len(summary['updated'])} updated, "
        f"{len(summary['verified_only'])} verified only, "
        f"{len(summary['failed'])} failed, "
        f"{len(summary['stale'])} stale"
    )
    if summary["failed"]:
        print("failed apps: " + ", ".join(summary["failed"]))
    if summary["stale"]:
        print("stale apps: " + ", ".join(summary["stale"]))
    if args.summary_json:
        args.summary_json.write_text(json.dumps(summary, indent=2) + "\n")

    print("claude/grok: pinned vendor feeds stay manual")
    if content_changed or stamped:
        print("catalog entries changed; re-sign before merging")
    else:
        print("catalog is current")
    return 0


if __name__ == "__main__":
    sys.exit(main())
