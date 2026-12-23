#!/usr/bin/env python3
"""Track Installomator coverage and propose new catalog entries.

The public catalog is hand-reviewed. This script does the discovery part:

* reads every Installomator label from upstream,
* ranks apps with Homebrew's public cask analytics as a popularity proxy,
* matches them against ``catalog/*.toml``,
* reports which apps are covered, ready to add, or missing metadata,
* writes reviewable TOML drafts for apps whose metadata is complete,
* records a deterministic snapshot so the weekly job can report what is new.

It never executes an Installomator label. Upstream label text is treated as
untrusted data: only a small set of static fields is read.
"""

from __future__ import annotations

import argparse
import json
import re
import tarfile
import tempfile
import unicodedata
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Iterable

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "catalog"
OVERRIDES = ROOT / "scripts" / "installomator-overrides.json"
HOMEBREW_MAP = ROOT / "scripts" / "homebrew-casks.json"
BUNDLE_HINTS = ROOT / "scripts" / "installomator-bundle-ids.json"
DEFAULT_STATE = ROOT / "coverage" / "installomator.json"

INSTALLOMATOR_ARCHIVE = (
    "https://github.com/Installomator/Installomator/archive/refs/heads/main.tar.gz"
)
CASK_INDEX = "https://formulae.brew.sh/api/cask.json"
CASK_ANALYTICS = "https://formulae.brew.sh/api/analytics/cask-install/365d.json"
USER_AGENT = "hammer-control-installomator-coverage/1.0"

SUPPORTED_TYPES = {
    "dmg": "dmg",
    "pkg": "pkg",
    "zip": "zip",
    "pkgInDmg": "pkg_in_dmg",
    "pkgInZip": "pkg_in_zip",
    "tbz": "tar",
    "appInDmgInZip": "app_in_dmg_in_zip",
    "pkgInDmgInZip": "pkg_in_dmg_in_zip",
    "appindmg": "dmg",
}
UNSUPPORTED_TYPES = {
    "bz2",
}

# A quit key that points at an updater rather than the app bundle is not a
# usable CFBundleIdentifier. Office and Google suites are the common cases.
UPDATER_HINTS = (
    "autoupdate",
    "softwareupdate",
    "updater",
    "shipit",
    "keystone",
    "sparkle",
    "helper",
    "daemon",
)
VERSION_SUFFIX_RE = re.compile(r"\d[^0-9.]")


# ---------------------------------------------------------------------------
# Small utilities


def fetch_bytes(url: str, timeout: int = 120) -> bytes:
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return response.read()


def fetch_json(url: str) -> Any:
    return json.loads(fetch_bytes(url).decode("utf-8"))


def normalize(value: str | None) -> str:
    """Normalize an app name for matching, without collapsing real words."""
    value = unicodedata.normalize("NFKD", value or "").lower().strip()
    value = re.sub(r"\.app$", "", value)
    return re.sub(r"[^a-z0-9]+", "", value)


def slugify(value: str) -> str:
    value = unicodedata.normalize("NFKD", value or "").lower().strip()
    value = re.sub(r"\.app$", "", value)
    value = re.sub(r"[^a-z0-9]+", "-", value).strip("-")
    return value or "app"


def is_reverse_dns(value: str | None) -> bool:
    return bool(
        value
        and "." in value
        and not any(character.isspace() for character in value)
        and re.fullmatch(r"[A-Za-z0-9._-]+", value)
    )


def is_team_id(value: str | None) -> bool:
    return bool(value and len(value) == 10 and value.isalnum())


def leading_version_needed(version: str | None) -> bool:
    if not version:
        return False
    return bool(VERSION_SUFFIX_RE.search(version))


def parse_int(value: str | int | None) -> int:
    if isinstance(value, int):
        return value
    if not value:
        return 0
    try:
        return int(str(value).replace(",", ""))
    except ValueError:
        return 0


def dump_json(path: Path, data: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n")


def url_serves_file(url: str, timeout: int = 45) -> bool | None:
    """Check a download URL without downloading the artifact.

    Returns True when the URL serves something other than HTML, False when it
    is clearly broken, and None when the check itself was inconclusive.
    """
    headers = {"User-Agent": USER_AGENT}
    request = urllib.request.Request(url, method="HEAD", headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            content_type = response.headers.get_content_type()
            return response.status < 400 and content_type != "text/html"
    except urllib.error.HTTPError as error:
        if error.code not in (403, 405, 501):
            return False
    except Exception:  # noqa: BLE001 - fall back to a ranged GET
        pass

    request = urllib.request.Request(
        url, headers={**headers, "Range": "bytes=0-1023"}
    )
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            response.read(64)
            content_type = response.headers.get_content_type()
            return response.status < 400 and content_type != "text/html"
    except urllib.error.HTTPError:
        return False
    except Exception:  # noqa: BLE001 - TLS or network quirks are inconclusive
        return None


# ---------------------------------------------------------------------------
# Catalog parsing. The catalog format is a deliberately small TOML subset, so
# a dependency-free reader keeps this script usable with the system Python.


def _strip_comment(value: str) -> str:
    quote = None
    escaped = False
    for index, character in enumerate(value):
        if escaped:
            escaped = False
            continue
        if character == "\\" and quote == '"':
            escaped = True
            continue
        if character in ('"', "'"):
            if quote is None:
                quote = character
            elif quote == character:
                quote = None
            continue
        if character == "#" and quote is None:
            return value[:index].rstrip()
    return value.strip()


def _parse_string(value: str) -> str:
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] == '"':
        try:
            return json.loads(value)
        except json.JSONDecodeError:
            return value[1:-1]
    if len(value) >= 2 and value[0] == value[-1] == "'":
        return value[1:-1]
    return value


def _split_array(value: str) -> list[str]:
    inner = value.strip()[1:-1].strip()
    if not inner:
        return []
    parts: list[str] = []
    current: list[str] = []
    quote = None
    escaped = False
    for character in inner:
        if escaped:
            current.append(character)
            escaped = False
            continue
        if character == "\\" and quote == '"':
            current.append(character)
            escaped = True
            continue
        if character in ('"', "'"):
            if quote is None:
                quote = character
            elif quote == character:
                quote = None
            current.append(character)
            continue
        if character == "," and quote is None:
            parts.append("".join(current).strip())
            current = []
            continue
        current.append(character)
    parts.append("".join(current).strip())
    return [_parse_string(part) for part in parts if part.strip()]


def _parse_inline_table(value: str) -> dict[str, Any]:
    inner = value.strip()[1:-1].strip()
    if not inner:
        return {}
    parts: list[str] = []
    current: list[str] = []
    quote = None
    escaped = False
    for character in inner:
        if escaped:
            current.append(character)
            escaped = False
            continue
        if character == "\\" and quote == '"':
            current.append(character)
            escaped = True
            continue
        if character in ('"', "'"):
            if quote is None:
                quote = character
            elif quote == character:
                quote = None
            current.append(character)
            continue
        if character == "," and quote is None:
            parts.append("".join(current).strip())
            current = []
            continue
        current.append(character)
    parts.append("".join(current).strip())
    table: dict[str, Any] = {}
    for part in parts:
        if "=" not in part:
            continue
        key, raw_value = part.split("=", 1)
        table[key.strip().strip('"')] = _parse_string(raw_value)
    return table


def parse_toml(text: str) -> dict[str, Any]:
    data: dict[str, Any] = {}
    section: str | None = None
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("[") and line.endswith("]"):
            section = line[1:-1].strip()
            data.setdefault(section, {})
            continue
        if "=" not in line:
            continue
        key, raw_value = line.split("=", 1)
        key = key.strip()
        raw_value = _strip_comment(raw_value)
        if raw_value.startswith("{") and raw_value.endswith("}"):
            value: Any = _parse_inline_table(raw_value)
        elif raw_value.startswith("[") and raw_value.endswith("]"):
            value: Any = _split_array(raw_value)
        elif raw_value in ("true", "false"):
            value = raw_value == "true"
        elif re.fullmatch(r"-?\d+", raw_value):
            value = int(raw_value)
        else:
            value = _parse_string(raw_value)
        if section is None:
            data[key] = value
        else:
            data[section][key] = value
    return data


@dataclass
class CatalogEntry:
    id: str
    name: str
    bundle_id: str
    install_path: str
    installer_type: str
    install_mode: str
    managed_by: str | None
    data: dict[str, Any]


def load_catalog(directory: Path) -> dict[str, CatalogEntry]:
    entries: dict[str, CatalogEntry] = {}
    if not directory.exists():
        return entries
    for path in sorted(directory.glob("*.toml")):
        data = parse_toml(path.read_text(encoding="utf-8"))
        app_id = str(data.get("id") or path.stem)
        entries[app_id] = CatalogEntry(
            id=app_id,
            name=str(data.get("name") or ""),
            bundle_id=str(data.get("bundle_id") or ""),
            install_path=str(data.get("install_path") or ""),
            installer_type=str(data.get("installer_type") or "pkg"),
            install_mode=str(data.get("install_mode") or "install"),
            managed_by=data.get("managed_by"),
            data=data,
        )
    return entries


# ---------------------------------------------------------------------------
# Installomator labels


@dataclass
class Label:
    label: str
    name: str
    installer_type: str | None
    download_url: str | None
    dynamic_url: bool
    team_id: str | None
    blocking_processes: list[str] = field(default_factory=list)
    version_key: str | None = None
    app_name: str | None = None
    deprecated: bool = False
    raw: str = ""


def _label_value(text: str, key: str) -> str | None:
    match = re.search(
        rf"^\s*{re.escape(key)}[ \t]*=[ \t]*\"([^\"]*)\"", text, re.MULTILINE
    )
    if match:
        return match.group(1)
    match = re.search(
        rf"^\s*{re.escape(key)}[ \t]*=[ \t]*'([^']*)'", text, re.MULTILINE
    )
    return match.group(1) if match else None


def _label_array(text: str, key: str) -> list[str]:
    match = re.search(
        rf"^\s*{re.escape(key)}[ \t]*=\((.*?)\)", text, re.MULTILINE | re.DOTALL
    )
    if not match:
        return []
    values: list[str] = []
    for quoted, single, bare in re.findall(
        r'"([^"]*)"|\'([^\']*)\'|([^\s]+)', match.group(1)
    ):
        value = quoted or single or bare
        if value and value not in ("\\",):
            values.append(value)
    return values


def parse_label_text(text: str, label: str) -> Label | None:
    name = _label_value(text, "name")
    if not name:
        return None
    download = _label_value(text, "downloadURL")
    dynamic = False
    if download is None:
        match = re.search(r"^\s*downloadURL\s*=\s*(.+)$", text, re.MULTILINE)
        if match and "$(" in match.group(1):
            dynamic = True
    deprecated = bool(
        re.search(r"should not be used|is deprecated|has been deprecated", text, re.I)
    )
    return Label(
        label=label,
        name=name,
        installer_type=_label_value(text, "type"),
        download_url=download,
        dynamic_url=dynamic,
        team_id=_label_value(text, "expectedTeamID"),
        blocking_processes=_label_array(text, "blockingProcesses"),
        version_key=_label_value(text, "versionKey"),
        app_name=_label_value(text, "appName"),
        deprecated=deprecated,
        raw=text,
    )


def parse_label_file(path: Path) -> Label | None:
    text = path.read_text(encoding="utf-8", errors="replace")
    match = re.search(r"^([A-Za-z0-9_.-]+)\)\s*$", text, re.MULTILINE)
    if not match:
        return None
    return parse_label_text(text, match.group(1))


def load_labels_from_dir(directory: Path) -> dict[str, Label]:
    labels: dict[str, Label] = {}
    for path in sorted(directory.glob("*.sh")):
        label = parse_label_file(path)
        if label:
            labels[label.label] = label
    return labels


def load_labels_from_archive(path: Path) -> dict[str, Label]:
    labels: dict[str, Label] = {}
    with tarfile.open(path, "r:gz") as archive:
        for member in archive.getmembers():
            if not member.isfile():
                continue
            parts = Path(member.name).parts
            if "fragments" not in parts or "labels" not in parts:
                continue
            if not member.name.endswith(".sh"):
                continue
            handle = archive.extractfile(member)
            if handle is None:
                continue
            text = handle.read().decode("utf-8", errors="replace")
            match = re.search(r"^([A-Za-z0-9_.-]+)\)\s*$", text, re.MULTILINE)
            if not match:
                continue
            label = parse_label_text(text, match.group(1))
            if label:
                labels[label.label] = label
    return labels


def download_labels() -> dict[str, Label]:
    with tempfile.TemporaryDirectory(prefix="hammer-control-installomator-") as tmp:
        archive = Path(tmp) / "installomator.tar.gz"
        archive.write_bytes(fetch_bytes(INSTALLOMATOR_ARCHIVE))
        return load_labels_from_archive(archive)


# ---------------------------------------------------------------------------
# Homebrew cask data


@dataclass
class Cask:
    token: str
    version: str | None
    url: str | None
    app_name: str | None
    app_path: str | None
    bundle_id: str | None
    download_urls: dict[str, str] = field(default_factory=dict)
    raw: dict[str, Any] = field(default_factory=dict)


def _iter_artifacts(cask: dict[str, Any], key: str) -> Iterable[Any]:
    for artifact in cask.get("artifacts", []) or []:
        value = artifact.get(key)
        if isinstance(value, list):
            for item in value:
                yield item
        elif value is not None:
            yield value


def _artifact_apps(cask: dict[str, Any]) -> list[tuple[str, str | None]]:
    apps: list[tuple[str, str | None]] = []
    for artifact in cask.get("artifacts", []) or []:
        app_value = artifact.get("app")
        if isinstance(app_value, str):
            app_names = [app_value]
        elif isinstance(app_value, list):
            app_names = [value for value in app_value if isinstance(value, str)]
        else:
            continue
        target = artifact.get("target")
        for app_name in app_names:
            apps.append((app_name, target if isinstance(target, str) else None))
    return apps


def _quit_values(cask: dict[str, Any]) -> list[str]:
    values: list[str] = []
    for uninstall in _iter_artifacts(cask, "uninstall"):
        if not isinstance(uninstall, dict):
            continue
        quit_value = uninstall.get("quit")
        if isinstance(quit_value, str):
            values.append(quit_value)
        elif isinstance(quit_value, list):
            values.extend(value for value in quit_value if isinstance(value, str))
    return values


def _classify_arch(url: str | None) -> str | None:
    if not url:
        return None
    lowered = url.lower()
    if any(token in lowered for token in ("arm64", "aarch64", "apple-silicon")):
        return "arm64"
    if re.search(r"(?:^|[^a-z])arm(?:[^a-z]|$)", lowered):
        return "arm64"
    if re.search(
        r"(?:^|[^a-z0-9])(?:amd64|x86[_-]?64|x64|osx64|intel)(?:[^a-z0-9]|$)",
        lowered,
    ):
        return "x86_64"
    if "universal" in lowered:
        return "universal"
    return None


def _variation_urls(cask: dict[str, Any]) -> list[tuple[str, str]]:
    urls: list[tuple[str, str]] = []
    base_version = str(cask.get("version") or "")
    for variation in (cask.get("variations") or {}).values():
        if not isinstance(variation, dict):
            continue
        url = variation.get("url")
        version = variation.get("version")
        if not isinstance(url, str) or not url:
            continue
        # Never mix architectures from different releases.
        if version and base_version and str(version) != base_version:
            continue
        urls.append((str(version or base_version), url))
    return urls


def effective_installer_type(
    url: str | None,
    label_type: str | None,
    installer_type: str | None,
) -> str | None:
    if label_type == "pkgInDmg":
        return "pkg_in_dmg"
    if label_type == "pkgInZip":
        return "pkg_in_zip"
    if label_type == "tbz":
        return "tar"
    if label_type == "appInDmgInZip":
        return "app_in_dmg_in_zip"
    if label_type == "pkgInDmgInZip":
        return "pkg_in_dmg_in_zip"
    if not url:
        return installer_type
    lowered = url.lower()
    path = lowered.split("?", 1)[0]
    if path.endswith(".dmg") or "package=dmg" in lowered:
        return "dmg"
    if path.endswith(".pkg") or "package=pkg" in lowered:
        return "pkg"
    if path.endswith(".zip") or "extension=zip" in lowered:
        return "zip"
    if path.endswith((".tar.gz", ".tgz", ".tar.bz2", ".tbz", ".tar.xz", ".txz")):
        return "tar"
    return installer_type


def download_urls_for(cask: dict[str, Any], installer_type: str | None) -> dict[str, str]:
    base_url = cask.get("url")
    if not isinstance(base_url, str) or not base_url:
        return {}
    base_arch = _classify_arch(base_url)
    variations = _variation_urls(cask)
    intel = next(
        (url for _version, url in variations if _classify_arch(url) == "x86_64"),
        None,
    )
    arm = next(
        (url for _version, url in variations if _classify_arch(url) == "arm64"),
        None,
    )
    # Homebrew usually records the Intel/universal fallback as an unlabelled
    # variation when the base URL is Apple-silicon specific.
    fallback = next(
        (url for _version, url in variations if _classify_arch(url) is None),
        None,
    )

    if base_arch == "arm64":
        urls = {"arm64": base_url}
        if intel:
            urls["x86_64"] = intel
        elif fallback:
            urls["x86_64"] = fallback
        return urls
    if base_arch == "x86_64":
        urls = {"x86_64": base_url}
        if arm:
            urls["arm64"] = arm
        elif fallback:
            urls["arm64"] = fallback
        return urls
    if base_arch == "universal":
        return {"universal": base_url}

    # The base URL is an endpoint with no architecture token. Homebrew treats it
    # as the current default, and the catalog uses `universal` for these.
    return {"universal": base_url}


def derive_bundle_id(
    cask: dict[str, Any],
    token: str,
    label: Label,
    overrides: dict[str, Any],
) -> tuple[str | None, str | None]:
    bundled = overrides.get("bundle_ids") or {}
    for key in (token, f"label:{label.label}", f"cask:{token}"):
        value = bundled.get(key)
        if is_reverse_dns(value):
            return str(value), "override"

    candidates = _quit_values(cask)
    cleaned: list[tuple[int, str]] = []
    app_key = normalize(label.app_name or label.name)
    for value in candidates:
        if not is_reverse_dns(value):
            continue
        lowered = value.lower()
        if any(hint in lowered for hint in UPDATER_HINTS):
            continue
        score = 0
        if app_key and app_key in normalize(value):
            score += 2
        if token and normalize(token) in normalize(value):
            score += 1
        cleaned.append((score, value))
    if not cleaned:
        return None, None

    cleaned.sort(key=lambda item: (-item[0], item[1]))
    best_score, best = cleaned[0]
    if best_score == 0 and len(cleaned) > 1:
        # More than one unrelated identifier: do not guess.
        return None, None
    return best, "cask_uninstall_quit" if best_score else "cask_quit"


def build_cask_index(casks: Iterable[dict[str, Any]]) -> tuple[dict[str, dict], dict[str, list[dict]]]:
    by_token: dict[str, dict] = {}
    by_app: dict[str, list[dict]] = {}
    for cask in casks:
        token = cask.get("token")
        if not isinstance(token, str):
            continue
        by_token[token] = cask
        for app_name, _target in _artifact_apps(cask):
            by_app.setdefault(normalize(app_name), []).append(cask)
    return by_token, by_app


def choose_cask(
    label: Label,
    by_token: dict[str, dict],
    by_app: dict[str, list[dict]],
    overrides: dict[str, Any],
) -> dict | None:
    preferred = (overrides.get("preferred_casks") or {}).get(label.label)
    if preferred and preferred in by_token:
        return by_token[preferred]

    token_match = by_token.get(label.label)
    if token_match:
        return token_match

    candidates = list(by_app.get(normalize(label.name), []))
    app_name = label.app_name
    if app_name:
        candidates.extend(by_app.get(normalize(app_name), []))
    if not candidates:
        return None
    exact = [cask for cask in candidates if normalize(cask.get("token")) == normalize(label.label)]
    if exact:
        return exact[0]
    tokens = {str(cask.get("token")) for cask in candidates}
    if len(tokens) > 1:
        # Several casks ship an app with this name. Guessing here can assign the
        # wrong bundle ID, so leave it for a human or an explicit preference.
        return None
    return candidates[0]


# ---------------------------------------------------------------------------
# Coverage classification


@dataclass
class AppRecord:
    label: str
    name: str
    app_key: str
    cask: str | None
    popularity: int
    rank: int
    status: str
    catalog_id: str | None
    bundle_id: str | None
    team_id: str | None
    installer_type: str | None
    download_urls: dict[str, str]
    missing: list[str] = field(default_factory=list)
    reason: str | None = None
    label_data: Label | None = None

    def as_dict(self) -> dict[str, Any]:
        return {
            "label": self.label,
            "name": self.name,
            "app_key": self.app_key,
            "cask": self.cask,
            "popularity": self.popularity,
            "rank": self.rank,
            "status": self.status,
            "catalog_id": self.catalog_id,
            "bundle_id": self.bundle_id,
            "team_id": self.team_id,
            "installer_type": self.installer_type,
            "download_urls": self.download_urls,
            "missing": self.missing,
            "reason": self.reason,
        }


def catalog_matches(
    label: Label,
    cask: dict | None,
    bundle_id: str | None,
    catalog: dict[str, CatalogEntry],
    overrides: dict[str, Any],
) -> str | None:
    aliases = overrides.get("aliases") or {}
    if label.label in aliases and aliases[label.label] in catalog:
        return str(aliases[label.label])

    # A label can share a name with a catalog app even when its id differs.
    label_keys = {normalize(label.name), normalize(label.app_name)}
    for entry in catalog.values():
        if normalize(entry.name) in label_keys or normalize(entry.id) in label_keys:
            return entry.id
        if bundle_id and entry.bundle_id == bundle_id:
            return entry.id
        if cask:
            for app_name, _target in _artifact_apps(cask):
                if normalize(app_name) in {normalize(entry.install_path.rsplit("/", 1)[-1])}:
                    return entry.id

    # Many existing entries use a shorter id than the Installomator label.
    if cask:
        token_key = normalize(cask.get("token"))
        for entry in catalog.values():
            if normalize(entry.id) == token_key:
                return entry.id
    return None


def classify(
    labels: dict[str, Label],
    catalog: dict[str, CatalogEntry],
    by_token: dict[str, dict],
    by_app: dict[str, list[dict]],
    popularity: dict[str, int],
    overrides: dict[str, Any],
) -> list[AppRecord]:
    aliases = overrides.get("aliases") or {}
    ignore = overrides.get("ignore") or {}
    update_only = set(overrides.get("update_only") or [])
    duplicate_of = overrides.get("duplicate_of") or {}
    records: list[AppRecord] = []

    for label in labels.values():
        cask = choose_cask(label, by_token, by_app, overrides)
        token = str(cask.get("token")) if cask else None
        pop = popularity.get(token, 0) if token else 0
        cask_bundle, _source = (
            derive_bundle_id(cask, token, label, overrides) if cask and token else (None, None)
        )
        bundle_id = cask_bundle
        team_id = label.team_id if is_team_id(label.team_id) else None
        installer_type = SUPPORTED_TYPES.get(label.installer_type or "")
        if not installer_type and (label.installer_type or "") in UNSUPPORTED_TYPES:
            installer_type = None
        urls = download_urls_for(cask, label.installer_type) if cask else {}
        if urls:
            first_url = next(iter(urls.values()))
            installer_type = effective_installer_type(
                first_url, label.installer_type, installer_type
            )

        reason = None
        if label.label in ignore:
            status = "ignored"
            reason = str(ignore[label.label])
        elif label.deprecated:
            status = "ignored"
            reason = "upstream marks the label deprecated"
        else:
            catalog_id = catalog_matches(label, cask, bundle_id, catalog, overrides)
            if catalog_id:
                status = "covered"
                reason = f"covered by catalog/{catalog_id}.toml"
            elif (label.installer_type or "") in UNSUPPORTED_TYPES:
                status = "unsupported"
                reason = f"installer type {label.installer_type} is not supported"
            else:
                missing: list[str] = []
                if not cask:
                    missing.append("homebrew cask")
                if not bundle_id:
                    missing.append("bundle_id")
                if not team_id:
                    missing.append("expected_team_id")
                if not installer_type:
                    missing.append("installer_type")
                if not urls:
                    missing.append("download_url")
                if cask and str(cask.get("version") or "") in ("", "latest"):
                    missing.append("version_source")
                if missing:
                    status = "needs_metadata"
                    reason = "missing " + ", ".join(missing)
                else:
                    status = "candidate"
                    reason = "ready for review"

        catalog_id = catalog_matches(label, cask, bundle_id, catalog, overrides)
        records.append(
            AppRecord(
                label=label.label,
                name=label.name,
                app_key=duplicate_of.get(label.label, token or label.label),
                cask=token,
                popularity=pop,
                rank=0,
                status=status,
                catalog_id=catalog_id if status != "ignored" else None,
                bundle_id=bundle_id,
                team_id=team_id,
                installer_type=installer_type,
                download_urls=urls,
                missing=([reason] if status in ("needs_metadata", "unsupported") else []),
                reason=reason,
                label_data=label,
            )
        )

    # Rank unique apps, not labels. Duplicate labels for one app share a rank.
    best: dict[str, int] = {}
    for record in records:
        best[record.app_key] = max(best.get(record.app_key, 0), record.popularity)
    ranked = sorted(
        best.items(),
        key=lambda item: (-item[1], item[0]),
    )
    ranks = {key: index + 1 for index, (key, _count) in enumerate(ranked)}
    for record in records:
        record.rank = ranks.get(record.app_key, len(ranks) + 1)
    return records


# ---------------------------------------------------------------------------
# Drafts and reports


def toml_string(value: str) -> str:
    return json.dumps(value, ensure_ascii=False)


def toml_array(values: Iterable[str]) -> str:
    return "[" + ", ".join(toml_string(value) for value in values) + "]"


def install_path_for(record: AppRecord, cask: dict | None, label: Label) -> str:
    if cask:
        apps = _artifact_apps(cask)
        for app_name, target in apps:
            if target and target.startswith("/Applications/"):
                return target
            if normalize(app_name) in (normalize(label.app_name), normalize(label.name), normalize(label.name + ".app")):
                return f"/Applications/{app_name}"
        if apps:
            return f"/Applications/{apps[0][0]}"
    name = label.app_name or (record.name + ".app")
    if not name.endswith(".app"):
        name += ".app"
    return f"/Applications/{name}"


def draft_app_id(record: AppRecord, overrides: dict[str, Any]) -> str:
    overrides_by_label = overrides.get("id_overrides") or {}
    return str(overrides_by_label.get(record.label) or slugify(record.cask or record.label))


def write_drafts(
    records: list[AppRecord],
    cask_index: dict[str, dict],
    catalog: dict[str, CatalogEntry],
    overrides: dict[str, Any],
    directory: Path,
    limit: int,
    verify_urls: bool = False,
    max_rank: int | None = None,
) -> list[Path]:
    directory.mkdir(parents=True, exist_ok=True)
    written: list[Path] = []
    used_ids: set[str] = set()
    for record in sorted(records, key=lambda item: (item.rank, item.label)):
        if len(written) >= limit:
            break
        if record.status != "candidate" or not record.label_data or not record.cask:
            continue
        if max_rank is not None and record.rank > max_rank:
            continue
        cask = cask_index.get(record.cask)
        if not cask:
            continue
        app_id = draft_app_id(record, overrides)
        if app_id in catalog or app_id in used_ids:
            continue
        if verify_urls:
            checked: dict[str, str] = {}
            for architecture, url in record.download_urls.items():
                reachable = url_serves_file(url)
                if reachable is False:
                    continue
                checked[architecture] = url
            if not checked or checked != record.download_urls:
                record.download_urls = checked
            if not checked:
                continue
        text = draft_toml_with_cask(record, cask, app_id, overrides)
        if text is None:
            continue
        path = directory / f"{app_id}.toml"
        path.write_text(text, encoding="utf-8")
        used_ids.add(app_id)
        written.append(path)
    return written


def draft_toml_with_cask(
    record: AppRecord,
    cask: dict,
    app_id: str,
    overrides: dict[str, Any],
) -> str | None:
    label = record.label_data
    if label is None or not record.bundle_id or not record.team_id or not record.download_urls:
        return None
    install_path = str(
        (overrides.get("install_path_overrides") or {}).get(label.label)
        or install_path_for(record, cask, label)
    )
    display_name = str(
        (overrides.get("name_overrides") or {}).get(label.label) or record.name
    )
    cask_version = str(cask.get("version") or "")

    lines = [
        f"# Generated from Installomator label {toml_string(label.label)} and Homebrew cask {toml_string(record.cask or '')}.",
        "# Review the bundle ID, Team ID and install path against a signed build before merging.",
        f"id = {toml_string(app_id)}",
        f"name = {toml_string(display_name)}",
        f"bundle_id = {toml_string(record.bundle_id)}",
        f"install_path = {toml_string(install_path)}",
        f"installer_type = {toml_string(record.installer_type or 'pkg')}",
    ]
    if record.label in set(overrides.get("update_only") or []) or record.cask in set(
        overrides.get("update_only") or []
    ):
        lines.append('install_mode = "update_only"')
    lines.append(f"expected_team_id = {toml_string(record.team_id)}")
    if label.blocking_processes:
        lines.append(f"blocking_processes = {toml_array(label.blocking_processes)}")
    lines.extend(["", "[download_url]"])
    for arch in ("universal", "arm64", "x86_64"):
        if arch in record.download_urls:
            lines.append(f"{arch} = {toml_string(record.download_urls[arch])}")
    lines.extend(["", "[version_source]", 'type = "vendor_json"'])
    lines.append(
        f"url = {toml_string('https://formulae.brew.sh/api/cask/' + str(record.cask) + '.json')}"
    )
    lines.append('json_pointer = "/version"')
    if leading_version_needed(cask_version):
        lines.append("leading_version = true")
    return "\n".join(lines) + "\n"


def markdown_table(rows: list[list[str]], headers: list[str]) -> str:
    if not rows:
        return "_None._"
    output = [
        "| " + " | ".join(headers) + " |",
        "| " + " | ".join("---" for _ in headers) + " |",
    ]
    for row in rows:
        output.append("| " + " | ".join(cell.replace("|", "\\|") for cell in row) + " |")
    return "\n".join(output)


def summarize(records: list[AppRecord], labels_total: int) -> dict[str, Any]:
    groups: dict[str, dict[str, Any]] = {}
    for record in records:
        group = groups.setdefault(
            record.app_key,
            {"rank": record.rank, "popularity": record.popularity, "statuses": set()},
        )
        group["rank"] = min(group["rank"], record.rank)
        group["popularity"] = max(group["popularity"], record.popularity)
        group["statuses"].add(record.status)

    top = [group for group in groups.values() if group["rank"] <= 500]
    covered = sum(1 for group in groups.values() if "covered" in group["statuses"])
    top_covered = sum(1 for group in top if "covered" in group["statuses"])
    return {
        "labels_total": labels_total,
        "apps_total": len(groups),
        "covered": covered,
        "candidates": sum(1 for record in records if record.status == "candidate"),
        "needs_metadata": sum(1 for record in records if record.status == "needs_metadata"),
        "unsupported": sum(1 for record in records if record.status == "unsupported"),
        "ignored": sum(1 for record in records if record.status == "ignored"),
        "top_target": 500,
        "top_covered": top_covered,
        "top_coverage_percent": round(100.0 * top_covered / 500, 1),
        "top_candidates": sum(
            1 for group in top if "candidate" in group["statuses"]
        ),
        "top_needs_metadata": sum(
            1 for group in top if "needs_metadata" in group["statuses"]
        ),
    }


def build_report(
    records: list[AppRecord],
    summary: dict[str, Any],
    previous: dict[str, Any] | None,
    drafts: list[Path],
) -> str:
    status_order = {"candidate": 0, "needs_metadata": 1, "covered": 2}
    candidates = sorted(
        [record for record in records if record.status == "candidate"],
        key=lambda record: (record.rank, status_order.get(record.status, 9), record.name),
    )
    missing = sorted(
        [record for record in records if record.status == "needs_metadata"],
        key=lambda record: (record.rank, record.name),
    )
    previous_labels = set((previous or {}).get("labels", {})) if previous else set()
    new_records = [record for record in records if record.label not in previous_labels]
    new_records.sort(key=lambda record: (record.rank, record.name))

    lines = [
        "## Installomator coverage",
        "",
        f"- Installomator labels: **{summary['labels_total']}**",
        f"- Unique apps tracked: **{summary['apps_total']}**",
        f"- Covered by our catalog: **{summary['covered']}**",
        f"- Ready for review: **{summary['candidates']}**",
        f"- Needs metadata: **{summary['needs_metadata']}**",
        f"- Ignored or out of scope: **{summary['ignored'] + summary['unsupported']}**",
        f"- Top {summary['top_target']} coverage: **{summary['top_covered']}/{summary['top_target']}** ({summary['top_coverage_percent']}%)",
        f"- Generated drafts in this run: **{len(drafts)}**",
        "",
        "Popularity is the Homebrew cask install count for the last 365 days. It is a proxy, not a market ranking; the ordering is easy to replace in one place.",
    ]

    if new_records:
        lines.extend(
            [
                "",
                "### New upstream labels",
                "",
                markdown_table(
                    [
                        [
                            record.label,
                            record.name,
                            record.cask or "",
                            str(record.popularity),
                            record.status,
                        ]
                        for record in new_records[:50]
                    ],
                    ["label", "name", "cask", "installs", "status"],
                ),
            ]
        )
        if len(new_records) > 50:
            lines.append(f"\n_And {len(new_records) - 50} more new labels._")

    lines.extend(
        [
            "",
            "### Ready to add",
            "",
            markdown_table(
                [
                    [
                        str(record.rank),
                        record.label,
                        record.name,
                        record.cask or "",
                        record.bundle_id or "",
                        record.installer_type or "",
                        f"{record.popularity:,}",
                    ]
                    for record in candidates[:40]
                ],
                ["rank", "label", "name", "cask", "bundle_id", "type", "installs"],
            ),
            "",
            "### Needs metadata",
            "",
            markdown_table(
                [
                    [
                        str(record.rank),
                        record.label,
                        record.name,
                        record.cask or "",
                        record.reason or "",
                        f"{record.popularity:,}",
                    ]
                    for record in missing[:40]
                ],
                ["rank", "label", "name", "cask", "missing", "installs"],
            ),
            "",
            "### Next step",
            "",
            "Review the generated drafts, verify the bundle ID and Team ID against a signed app, then merge. The catalog gate intentionally refuses new apps without review.",
        ]
    )
    return "\n".join(lines) + "\n"


def state_document(
    records: list[AppRecord],
    summary: dict[str, Any],
    labels: dict[str, Label],
    source: dict[str, Any],
) -> dict[str, Any]:
    return {
        "schema_version": 1,
        "source": source,
        "summary": summary,
        "labels": {
            record.label: {
                "name": record.name,
                "app_key": record.app_key,
                "cask": record.cask,
                "popularity": record.popularity,
                "rank": record.rank,
                "status": record.status,
                "catalog_id": record.catalog_id,
                "bundle_id": record.bundle_id,
                "team_id": record.team_id,
                "installer_type": record.installer_type,
                "reason": record.reason,
            }
            for record in sorted(records, key=lambda item: item.label)
        },
        "labels_total": len(labels),
    }


def merge_homebrew_map(
    records: list[AppRecord],
    catalog: dict[str, CatalogEntry],
    path: Path,
    overrides: dict[str, Any],
) -> bool:
    try:
        mapping = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        mapping = {}
    changed = False
    for record in records:
        if record.status not in ("candidate", "covered") or not record.cask:
            continue
        if record.cask in set(overrides.get("no_homebrew_refresh") or []):
            continue
        app_id = draft_app_id(record, overrides)
        if app_id not in catalog or app_id in mapping:
            continue
        mapping[app_id] = record.cask
        changed = True
    if changed:
        path.write_text(json.dumps(dict(sorted(mapping.items())), indent=2) + "\n")
    return changed


# ---------------------------------------------------------------------------
# CLI


def load_overrides(path: Path) -> dict[str, Any]:
    data: dict[str, Any] = {}
    if path.exists():
        data = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(data, dict):
            raise SystemExit(f"{path}: overrides must be a JSON object")

    # Auto-derived cask hints never override a curated bundle-ID override.
    if BUNDLE_HINTS.exists():
        hints = json.loads(BUNDLE_HINTS.read_text(encoding="utf-8"))
        merged = dict(hints.get("bundle_ids") or {})
        merged.update(data.get("bundle_ids") or {})
        data["bundle_ids"] = merged
    return data


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Track Installomator applications and propose catalog entries."
    )
    parser.add_argument("--catalog-dir", type=Path, default=CATALOG)
    parser.add_argument("--overrides", type=Path, default=OVERRIDES)
    parser.add_argument("--homebrew-map", type=Path, default=HOMEBREW_MAP)
    parser.add_argument("--state", type=Path, help="write a deterministic snapshot here")
    parser.add_argument("--previous-state", type=Path, help="compare with this snapshot")
    parser.add_argument("--report", type=Path, help="write a Markdown report here")
    parser.add_argument("--json-out", type=Path, help="write machine-readable results here")
    parser.add_argument("--drafts", type=Path, help="write generated TOML drafts here")
    parser.add_argument("--draft-limit", type=int, default=25)
    parser.add_argument(
        "--max-rank",
        type=int,
        help="only draft apps at or above this popularity rank",
    )
    parser.add_argument(
        "--verify-urls",
        action="store_true",
        help="drop draft download URLs that do not serve a file",
    )
    parser.add_argument("--update-homebrew-map", action="store_true")
    parser.add_argument("--labels-archive", type=Path, help="local Installomator tarball")
    parser.add_argument("--labels-dir", type=Path, help="local fragments/labels directory")
    parser.add_argument("--casks-json", type=Path, help="local Homebrew cask index")
    parser.add_argument("--analytics-json", type=Path, help="local Homebrew analytics")
    parser.add_argument("--no-network", action="store_true", help="only use local inputs")
    parser.add_argument("--quiet", action="store_true")
    args = parser.parse_args(argv)

    overrides = load_overrides(args.overrides)
    catalog = load_catalog(args.catalog_dir)

    if args.labels_dir:
        labels = load_labels_from_dir(args.labels_dir)
        source = {"repository": "Installomator/Installomator", "ref": "local labels"}
    elif args.labels_archive:
        labels = load_labels_from_archive(args.labels_archive)
        source = {"repository": "Installomator/Installomator", "ref": args.labels_archive.name}
    else:
        if args.no_network:
            raise SystemExit("--no-network needs --labels-dir or --labels-archive")
        labels = download_labels()
        source = {"repository": "Installomator/Installomator", "ref": "main"}

    if args.casks_json:
        casks = json.loads(args.casks_json.read_text(encoding="utf-8"))
    else:
        if args.no_network:
            raise SystemExit("--no-network needs --casks-json")
        casks = fetch_json(CASK_INDEX)

    if args.analytics_json:
        analytics = json.loads(args.analytics_json.read_text(encoding="utf-8"))
    else:
        if args.no_network:
            analytics = {"items": []}
        else:
            analytics = fetch_json(CASK_ANALYTICS)

    popularity = {
        str(item.get("cask")): parse_int(item.get("count"))
        for item in analytics.get("items", [])
        if item.get("cask")
    }
    by_token, by_app = build_cask_index(casks)
    records = classify(labels, catalog, by_token, by_app, popularity, overrides)
    summary = summarize(records, len(labels))

    previous = None
    if args.previous_state and args.previous_state.exists():
        try:
            previous = json.loads(args.previous_state.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            previous = None

    drafts: list[Path] = []
    if args.drafts:
        drafts = write_drafts(
            records,
            by_token,
            catalog,
            overrides,
            args.drafts,
            max(0, args.draft_limit),
            verify_urls=args.verify_urls,
            max_rank=args.max_rank,
        )

    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(
            build_report(records, summary, previous, drafts), encoding="utf-8"
        )
    if args.json_out:
        dump_json(
            args.json_out,
            {
                "summary": summary,
                "drafts": [str(path) for path in drafts],
                "apps": [record.as_dict() for record in records],
            },
        )
    if args.state:
        dump_json(
            args.state,
            state_document(records, summary, labels, source),
        )
    if args.update_homebrew_map:
        merge_homebrew_map(records, catalog, args.homebrew_map, overrides)

    if not args.quiet:
        print(
            "installomator coverage: "
            f"{summary['covered']} covered, "
            f"{summary['candidates']} ready, "
            f"{summary['needs_metadata']} need metadata, "
            f"{summary['top_covered']}/500 top apps covered"
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
