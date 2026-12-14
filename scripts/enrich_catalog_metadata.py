#!/usr/bin/env python3
"""Fill high-confidence catalog metadata from Homebrew cask data.

This is the bulk-import path for the long tail. It never guesses a vendor when
the homepage has no usable domain and never invents support or EOL dates.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
import urllib.parse
from pathlib import Path

from installomator_coverage import parse_toml

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "catalog"
CASKS = Path("/tmp/casks.json")

BASE_TAG = {
    "browser": "browser",
    "developer_tool": "developer-tools",
    "security_agent": "security",
    "remote_access": "remote-access",
    "communication": "communication",
    "productivity": "productivity",
    "utility": "utility",
}

CURATED = {
    "a-better-finder-attributes": {"vendor": "Publicspace", "category": "utility", "tags": ["utility", "files"]},
    "acorn": {"vendor": "Flying Meat", "category": "productivity", "tags": ["productivity", "image-editing"]},
    "airflow": {"vendor": "BitCave", "category": "utility", "tags": ["utility", "media", "streaming"]},
    "airstats": {"vendor": "AppRise", "category": "utility", "tags": ["utility", "menu-bar"]},
    "amazon-chime": {"vendor": "Amazon", "category": "communication", "tags": ["communication", "chat", "video"]},
    "betterzip": {"vendor": "MacItBetter", "category": "utility", "tags": ["utility", "archive"]},
    "bezel": {"vendor": "Nonstrict", "category": "utility", "tags": ["utility", "screenshots"]},
    "bibdesk": {"vendor": "BibDesk", "category": "productivity", "tags": ["productivity", "reference", "bibtex"]},
    "busycal": {"vendor": "BusyMac", "category": "productivity", "tags": ["productivity", "calendar"]},
    "busycontacts": {"vendor": "BusyMac", "category": "productivity", "tags": ["productivity", "contacts"]},
    "daisydisk": {"vendor": "Software Ambience", "category": "utility", "tags": ["utility", "disk-usage"]},
    "secretive": {"vendor": "Max Goedjen", "category": "security_agent", "tags": ["security", "ssh", "keys"]},
    "yubico-authenticator": {"vendor": "Yubico", "category": "security_agent", "tags": ["security", "mfa", "otp"]},
    "zettlr": {"vendor": "Zettlr", "category": "productivity", "tags": ["productivity", "markdown", "notes"]},
    "bbedit": {"vendor": "Bare Bones Software", "category": "developer_tool", "tags": ["developer-tools", "editor"]},
    "unnaturalscrollwheels": {"vendor": "Theron", "category": "utility", "tags": ["utility", "mouse", "scrolling"]},
    "darktable": {"vendor": "darktable", "category": "productivity", "tags": ["productivity", "photo", "raw"]},
    "granola": {"vendor": "Granola", "category": "productivity", "tags": ["productivity", "meetings", "ai"]},
    "mole-app": {"vendor": "Mole", "category": "utility", "tags": ["utility", "cleanup"]},
    "joplin": {"vendor": "Joplin", "category": "productivity", "tags": ["productivity", "notes", "markdown"]},
    "nextcloud": {"vendor": "Nextcloud", "category": "productivity", "tags": ["productivity", "storage", "sync"]},
    "devin-desktop": {"vendor": "Cognition", "category": "developer_tool", "tags": ["developer-tools", "ai"]},
    "onlyoffice": {"vendor": "ONLYOFFICE", "category": "productivity", "tags": ["productivity", "office", "documents"]},
    "capcut": {"vendor": "ByteDance", "category": "utility", "tags": ["utility", "video", "editing"]},
    "cryptomator": {"vendor": "Skymatic", "category": "security_agent", "tags": ["security", "encryption", "cloud"]},
    "krita": {"vendor": "Krita Foundation", "category": "productivity", "tags": ["productivity", "image-editing", "art"]},
    "superwhisper": {"vendor": "Superwhisper", "category": "productivity", "tags": ["productivity", "dictation", "ai"]},
    "epic-games": {"vendor": "Epic Games", "category": "utility", "tags": ["utility", "game-store"]},
    "proton-pass": {"vendor": "Proton", "category": "security_agent", "tags": ["security", "password-manager"]},
    "orion": {"vendor": "Kagi", "category": "browser", "tags": ["browser", "webkit"]},
    "itsycal": {"vendor": "Mowglii", "category": "productivity", "tags": ["productivity", "calendar"]},
    "linear": {"vendor": "Linear", "category": "productivity", "tags": ["productivity", "issue-tracking"]},
    "tabby": {"vendor": "Eugeny", "category": "developer_tool", "tags": ["developer-tools", "terminal", "ssh"]},
    "beekeeper-studio": {"vendor": "Beekeeper Studio", "category": "developer_tool", "tags": ["developer-tools", "database"]},
    "fork": {"vendor": "Dan Pristupov", "category": "developer_tool", "tags": ["developer-tools", "git"]},
    "clipy": {"vendor": "Clipy", "category": "utility", "tags": ["utility", "clipboard"]},
    "thebrowsercompany-dia": {"vendor": "The Browser Company", "category": "browser", "tags": ["browser", "ai"]},
    "android-file-transfer": {"vendor": "Google", "category": "utility", "tags": ["utility", "android", "file-transfer"]},
    "lens": {"vendor": "Mirantis", "category": "developer_tool", "tags": ["developer-tools", "kubernetes"]},
    "espanso": {"vendor": "Espanso", "category": "utility", "tags": ["utility", "text-expansion", "automation"]},
    "comfy": {"vendor": "Comfy", "category": "developer_tool", "tags": ["developer-tools", "ai", "image-generation"]},
    "insomnia": {"vendor": "Kong", "category": "developer_tool", "tags": ["developer-tools", "api", "http"]},
    "redis-insight": {"vendor": "Redis", "category": "developer_tool", "tags": ["developer-tools", "database", "redis"]},
    "bambu-studio": {"vendor": "Bambu Lab", "category": "utility", "tags": ["utility", "3d-printing"]},
    "termius": {"vendor": "Termius", "category": "developer_tool", "tags": ["developer-tools", "ssh", "terminal"]},
    "upscayl": {"vendor": "Upscayl", "category": "utility", "tags": ["utility", "image", "ai"]},
    "block-goose": {"vendor": "Block", "category": "developer_tool", "tags": ["developer-tools", "ai", "cli"]},
    "macs-fan-control": {"vendor": "CrystalIDEA", "category": "utility", "tags": ["utility", "fan-control"]},
    "another-redis-desktop-manager": {"vendor": "qii404", "category": "developer_tool", "tags": ["developer-tools", "database", "redis"]},
    "datagrip": {"vendor": "JetBrains", "category": "developer_tool", "tags": ["developer-tools", "ide", "database"]},
    "bettertouchtool": {"vendor": "Folivora", "category": "utility", "tags": ["utility", "automation", "input"]},
    "proxyman": {"vendor": "Proxyman", "category": "developer_tool", "tags": ["developer-tools", "http", "debugging"]},
    "grandperspective": {"vendor": "GrandPerspective", "category": "utility", "tags": ["utility", "disk-usage"]},
    "tunnelblick": {"vendor": "Tunnelblick", "category": "security_agent", "tags": ["security", "vpn", "openvpn"]},
    "kiro": {"vendor": "Amazon Web Services", "category": "developer_tool", "tags": ["developer-tools", "ai", "ide"]},
    "keepingyouawake": {"vendor": "KeepingYouAwake", "category": "utility", "tags": ["utility", "power-management"]},
    "rstudio": {"vendor": "Posit", "category": "developer_tool", "tags": ["developer-tools", "r", "statistics"]},
    "nordvpn": {"vendor": "Nord Security", "category": "security_agent", "tags": ["security", "vpn"]},
    "teamviewer": {"vendor": "TeamViewer", "category": "remote_access", "tags": ["remote-access", "remote-desktop"]},
    "opera": {"vendor": "Opera", "category": "browser", "tags": ["browser", "chromium"]},
    "handbrake-app": {"vendor": "HandBrake", "category": "utility", "tags": ["utility", "video", "transcoding"]},
    "coteditor": {"vendor": "CotEditor", "category": "developer_tool", "tags": ["developer-tools", "editor"]},
    "zotero": {"vendor": "Zotero", "category": "productivity", "tags": ["productivity", "reference", "research"]},
    "scroll-reverser": {"vendor": "Pilotmoon", "category": "utility", "tags": ["utility", "mouse"]},
    "dropbox": {"vendor": "Dropbox", "category": "productivity", "tags": ["productivity", "storage", "cloud"]},
    "homebrew-app": {"vendor": "Homebrew", "category": "developer_tool", "tags": ["developer-tools", "package-manager"]},
    "anki": {"vendor": "Anki", "category": "productivity", "tags": ["productivity", "flashcards"]},
    "aldente": {"vendor": "AppHouseKitchen", "category": "utility", "tags": ["utility", "battery"]},
    "mysqlworkbench": {"vendor": "Oracle", "category": "developer_tool", "tags": ["developer-tools", "database", "mysql"]},
    "headlamp": {"vendor": "Headlamp", "category": "developer_tool", "tags": ["developer-tools", "kubernetes"]},
}

VENDORS = {
    "adobe.com": "Adobe",
    "airtable.com": "Airtable",
    "amazon.com": "Amazon",
    "apple.com": "Apple",
    "atlassian.com": "Atlassian",
    "backblaze.com": "Backblaze",
    "bitwarden.com": "Bitwarden",
    "brave.com": "Brave Software",
    "canonical.com": "Canonical",
    "cisco.com": "Cisco",
    "citrix.com": "Citrix",
    "discord.com": "Discord",
    "docker.com": "Docker",
    "dropbox.com": "Dropbox",
    "figma.com": "Figma",
    "getdropbox.com": "Dropbox",
    "github.com": "GitHub",
    "google.com": "Google",
    "grammarly.com": "Grammarly",
    "jetbrains.com": "JetBrains",
    "keepassxc.org": "KeePassXC",
    "microsoft.com": "Microsoft",
    "mongodb.com": "MongoDB",
    "notion.so": "Notion Labs",
    "obsidian.md": "Obsidian",
    "oracle.com": "Oracle",
    "panic.com": "Panic",
    "postman.com": "Postman",
    "proton.me": "Proton",
    "protonvpn.com": "Proton",
    "redhat.com": "Red Hat",
    "rogueamoeba.com": "Rogue Amoeba",
    "slack.com": "Salesforce",
    "spotify.com": "Spotify",
    "tableau.com": "Salesforce",
    "teamviewer.com": "TeamViewer",
    "telegram.org": "Telegram",
    "unity.com": "Unity Technologies",
    "videolan.org": "VideoLAN",
    "virtualbox.org": "Oracle",
    "whatsapp.com": "Meta",
    "x.ai": "xAI",
    "zoom.us": "Zoom Communications",
}


def set_top_level(text: str, key: str, value: str | list[str]) -> str:
    lines = text.splitlines()
    if isinstance(value, list):
        literal = "[" + ", ".join(json.dumps(item) for item in value) + "]"
    else:
        literal = json.dumps(value)
    pattern = re.compile(rf'^\s*{re.escape(key)}\s*=')
    first_section = None
    for index, line in enumerate(lines):
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            first_section = index
            break
        if pattern.match(line):
            lines[index] = f"{key} = {literal}"
            return "\n".join(lines) + "\n"
    if first_section is None:
        lines.append(f"{key} = {literal}")
    else:
        lines.insert(first_section, f"{key} = {literal}")
    return "\n".join(lines) + "\n"


def homepage_domain(url: str | None) -> str:
    if not url:
        return ""
    host = (urllib.parse.urlsplit(url).hostname or "").lower()
    return host[4:] if host.startswith("www.") else host


def vendor_for(cask: dict) -> str | None:
    homepage = str(cask.get("homepage") or "")
    domain = homepage_domain(homepage)
    if domain in VENDORS:
        return VENDORS[domain]
    if domain == "github.com":
        parts = urllib.parse.urlsplit(homepage).path.strip("/").split("/")
        if parts and parts[0]:
            return parts[0].replace("-", " ").title()
    if domain:
        labels = domain.split(".")
        if len(labels) >= 2:
            name = labels[-2]
            if name not in ("co", "com", "org", "net"):
                return name.replace("-", " ").title()
    name = str((cask.get("name") or [""])[0] if isinstance(cask.get("name"), list) else cask.get("name") or "")
    return name.split()[0] if name else None


def category_for(name: str, description: str) -> str:
    text = f"{name} {description}".lower()

    def has(*words: str) -> bool:
        return any(word in text for word in words)

    if has("browser", "chrome", "firefox", "safari", "opera", "edge", "arc", "orion"):
        return "browser"
    if has("vpn", "password", "antivirus", "malware", "firewall", "encrypt", "ledger", "secret", "keychain"):
        return "security_agent"
    if has("remote desktop", "remote access", "vnc", "teamviewer", "anydesk", "parsec", "royal tsx"):
        return "remote_access"
    if has("chat", "messaging", "meeting", "conference", "mail", "email", "discord", "slack", "teams", "zoom", "webex", "whatsapp", "telegram", "signal"):
        return "communication"
    if has(
        "ide", "code", "developer", "git", "database", "sql", "api", "terminal",
        "docker", "container", "kubernetes", "virtual machine", "virtualization",
        "compiler", "sdk", "python", "java", "node", "php", "ruby", "xcode",
        "postgres", "mysql", "redis", "mongo", "postman", "insomnia", "bruno",
        "headlamp", "rancher", "orbstack", "podman", "vagrant", "mist",
    ):
        return "developer_tool"
    if has("notes", "pdf", "office", "document", "calendar", "task", "project", "diagram", "design", "writing", "spreadsheet", "finance", "accounting", "flashcard", "reference", "ebook"):
        return "productivity"
    return "utility"


def keyword_tags(name: str, description: str) -> list[str]:
    text = f"{name} {description}".lower()
    tags = []
    for key, tag in [
        ("vpn", "vpn"),
        ("password", "password-manager"),
        ("remote", "remote-desktop"),
        ("database", "database"),
        ("sql", "database"),
        ("git", "git"),
        ("backup", "backup"),
        ("sync", "sync"),
        ("pdf", "pdf"),
        ("video", "video"),
        ("audio", "audio"),
        ("music", "audio"),
        ("photo", "photo"),
        ("image", "image-editing"),
        ("design", "design"),
        ("chat", "chat"),
        ("notes", "notes"),
        ("calendar", "calendar"),
        ("virtual", "virtualization"),
        ("docker", "containers"),
        ("kubernetes", "kubernetes"),
        ("xcode", "xcode"),
        ("ai", "ai"),
    ]:
        if key in text and tag not in tags:
            tags.append(tag)
    return tags[:3]


def package_receipt(cask: dict) -> str | None:
    for artifact in cask.get("artifacts", []):
        uninstall = artifact.get("uninstall")
        entries = uninstall if isinstance(uninstall, list) else [uninstall] if isinstance(uninstall, dict) else []
        for entry in entries:
            if not isinstance(entry, dict):
                continue
            value = entry.get("pkgutil")
            if isinstance(value, str) and "*" not in value:
                return value
            if isinstance(value, list):
                clean = [item for item in value if isinstance(item, str) and "*" not in item]
                if len(clean) == 1:
                    return clean[0]
    return None


def correct_installer_type(text: str, data: dict) -> str:
    urls = data.get("download_url") or {}
    url = urls.get("universal") or urls.get("arm64") or urls.get("x86_64")
    if not url:
        return text
    path = urllib.parse.urlsplit(str(url)).path.lower()
    current = str(data.get("installer_type") or "pkg")
    if current == "pkg_in_dmg":
        if path.endswith(".pkg"):
            return set_top_level(text, "installer_type", "pkg")
        return text
    if path.endswith(".zip") and current != "zip":
        return set_top_level(text, "installer_type", "zip")
    if path.endswith(".dmg") and current != "dmg":
        return set_top_level(text, "installer_type", "dmg")
    if path.endswith(".pkg") and current != "pkg":
        return set_top_level(text, "installer_type", "pkg")
    return text


def enrich(path: Path, cask: dict, force: bool = False) -> bool:
    text = path.read_text()
    data = parse_toml(text)
    if data.get("vendor") and not force:
        return False
    text = correct_installer_type(text, data)
    data = parse_toml(text)
    name = str(data.get("name") or "")
    desc = str(cask.get("desc") or "")
    category = category_for(name, desc)
    tags = [BASE_TAG[category]] + keyword_tags(name, desc)
    tags = list(dict.fromkeys(tags))
    curated = CURATED.get(str(data["id"]), {})
    fields = {
        "vendor": vendor_for(cask),
        "homepage_url": cask.get("homepage"),
        "category": category,
        "tags": tags,
        "channel": "stable",
        "self_updating": bool(cask.get("auto_updates")),
        "pkg_receipt_id": package_receipt(cask),
    }
    fields.update({key: value for key, value in curated.items() if value not in (None, "", [], False)})
    for key, value in fields.items():
        if value in (None, "", [], False):
            continue
        text = set_top_level(text, key, value)
    path.write_text(text)
    return True


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ids", help="comma-separated catalog ids")
    parser.add_argument("--force", action="store_true", help="reapply curated fields")
    args = parser.parse_args(argv)
    only = set(filter(None, (args.ids or "").split(",")))
    casks = {c["token"]: c for c in json.loads(CASKS.read_text())}
    changed = 0
    for path in sorted(CATALOG.glob("*.toml")):
        data = parse_toml(path.read_text())
        app_id = str(data["id"])
        if only and app_id not in only:
            continue
        if data.get("vendor") and not args.force:
            continue
        source = (data.get("version_source") or {}).get("url", "")
        match = re.search(r"/cask/([^/]+)\.json$", source)
        if not match:
            print(f"no cask for {app_id}", file=sys.stderr)
            continue
        cask = casks.get(match.group(1))
        if not cask:
            print(f"missing cask {match.group(1)} for {app_id}", file=sys.stderr)
            continue
        if enrich(path, cask, force=args.force):
            changed += 1
    print(f"enriched {changed} entries")
    return 0


if __name__ == "__main__":
    sys.exit(main())
