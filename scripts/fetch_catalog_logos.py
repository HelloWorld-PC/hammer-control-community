#!/usr/bin/env python3
"""Fetch official app icons from vendor installers.

This is the quality path behind ``catalog/logos``. It downloads one installer,
extracts the real ``.app`` bundle, renders its icon with Launch Services, and
deletes the installer. Runtime tools without an app bundle use an official
vendor logo instead.

Run locally on macOS; the committed PNGs are what CI consumes.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from catalog_logos import set_top_level

from installomator_coverage import parse_toml

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "catalog"
LOGOS = CATALOG / "logos"
SOURCES = ROOT / "scripts" / "logo-sources.json"
APPICON = ROOT / "scripts" / "appicon.swift"
NORMALIZE = ROOT / "scripts" / "normalize_logo.swift"
WORK = Path.home() / "Library/Caches/hammer-control/logo-work"

VENDOR_LOGOS = {
    "adobe-acrobat-reader": (
        "https://upload.wikimedia.org/wikipedia/commons/6/60/Adobe_Acrobat_Reader_icon_%282020%29.svg",
        "svg",
    ),
    "java-8": (
        "https://raw.githubusercontent.com/adoptium/adoptium.net/main/public/images/projects/temurin-project.svg",
        "svg",
    ),
    "java-21": (
        "https://raw.githubusercontent.com/adoptium/adoptium.net/main/public/images/projects/temurin-project.svg",
        "svg",
    ),
    "java-25": (
        "https://raw.githubusercontent.com/adoptium/adoptium.net/main/public/images/projects/temurin-project.svg",
        "svg",
    ),
    "node-lts": ("https://cdn.simpleicons.org/nodedotjs/5FA04E", "svg"),
    "anaconda": ("https://cdn.simpleicons.org/anaconda/44A833", "svg"),
    "aws-cli": (
        "https://awsfundamentals.com/assets/aws-icons/Arch_AWS-Command-Line-Interface_64.svg",
        "svg",
    ),
    "kicad": ("https://cdn.simpleicons.org/kicad/0B6B3A", "svg"),
    "microsoftedgebeta": (
        "https://upload.wikimedia.org/wikipedia/commons/9/98/Microsoft_Edge_logo_%282019%29.svg",
        "svg",
    ),
    "microsoftedgedev": (
        "https://upload.wikimedia.org/wikipedia/commons/9/98/Microsoft_Edge_logo_%282019%29.svg",
        "svg",
    ),
    "qgis-ltr": ("https://cdn.simpleicons.org/qgis/589632", "svg"),
    "basictex": ("https://cdn.simpleicons.org/latex/008080", "svg"),
    "desktoppr": ("https://github.com/scriptingosx.png?size=512", "png"),
    "miniconda": ("https://cdn.simpleicons.org/anaconda/44A833", "svg"),
    "vagrant": ("https://cdn.simpleicons.org/vagrant/1868F2", "svg"),
    "python-3.14": ("https://cdn.simpleicons.org/python/3776AB", "svg"),
    "python-3.15": ("https://cdn.simpleicons.org/python/3776AB", "svg"),
}

# Apps whose installers contain no useful app bundle. These use the vendor logo
# directly; they are tools, not application bundles.
VENDOR_ONLY = {
    "adobe-acrobat-reader",
    "anaconda",
    "aws-cli",
    "kicad",
    "microsoftedgebeta",
    "microsoftedgedev",
    "qgis-ltr",
    "basictex",
    "desktoppr",
    "miniconda",
    "vagrant",
    "java-8",
    "java-21",
    "java-25",
    "node-lts",
    "python-3.14",
    "python-3.15",
}

SKIP_NAMES = (
    "helper",
    "uninstall",
    "uninstaller",
    "updater",
    "reporter",
    "crash",
    "daemon",
    "uninstall",
)


def run(command: list[str], **kwargs) -> subprocess.CompletedProcess:
    return subprocess.run(command, check=True, capture_output=True, **kwargs)


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def download(url: str, destination: Path, headers: dict[str, str] | None = None) -> None:
    command = [
        "curl",
        "-fL",
        "--retry",
        "2",
        "--connect-timeout",
        "20",
        "--max-time",
        "1800",
        "-A",
        "hammer-control-catalog/1",
    ]
    for name, value in (headers or {}).items():
        command.extend(["-H", f"{name}: {value}"])
    command.extend(["-o", str(destination), url])
    run(command)


def find_app(root: Path, preferred: list[str]) -> Path | None:
    apps: list[Path] = []
    for current, dirs, _files in os.walk(root):
        keep: list[str] = []
        for directory in dirs:
            path = Path(current) / directory
            if directory.endswith(".app"):
                apps.append(path)
                continue
            if directory in ("Payload", "Applications") or True:
                keep.append(directory)
        dirs[:] = keep

    def usable(path: Path) -> bool:
        lowered = path.name.lower()
        return not any(token in lowered for token in SKIP_NAMES)

    apps = [app for app in apps if usable(app)]
    for wanted in preferred:
        wanted = wanted.lower()
        for app in apps:
            if app.name.lower() == wanted:
                return app
    for app in apps:
        if "helper" not in app.name.lower():
            return app
    return apps[0] if apps else None


def preferred_names(data: dict) -> list[str]:
    names = []
    install_path = str(data.get("install_path") or "")
    if install_path.endswith(".app"):
        names.append(Path(install_path).name)
    name = str(data.get("name") or "")
    if name:
        names.append(f"{name}.app")
    return names


def bundle_id_from_app(app: Path) -> str | None:
    plist = app / "Contents/Info.plist"
    if not plist.exists():
        return None
    try:
        with plist.open("rb") as handle:
            value = plistlib.load(handle).get("CFBundleIdentifier")
        return str(value) if value else None
    except Exception:  # noqa: BLE001 - a malformed plist is reported as no id
        return None


def team_id_from_app(app: Path) -> str | None:
    result = subprocess.run(
        ["codesign", "-d", "--verbose=4", str(app)],
        capture_output=True,
        text=True,
    )
    match = re.search(r"TeamIdentifier=([A-Z0-9]+)", result.stderr)
    return match.group(1) if match else None


def render_app_icon(app: Path, output: Path, work: Path) -> None:
    raw = work / "app-icon-1024.png"
    run(["swift", str(APPICON), str(app), str(raw)])
    run(["sips", "-z", "256", "256", str(raw), "--out", str(output)])


def render_vendor_logo(url: str, kind: str, output: Path, work: Path) -> None:
    source = work / f"vendor.{kind}"
    download(url, source)
    if kind == "svg":
        png = work / "vendor.png"
        run(
            [
                "rsvg-convert",
                "-w",
                "1024",
                "-h",
                "1024",
                "-o",
                str(png),
                str(source),
            ]
        )
        source = png
    normalized = work / "vendor-normalized.png"
    run(["swift", str(NORMALIZE), str(source), str(normalized)])
    run(["sips", "-z", "256", "256", str(normalized), "--out", str(output)])


def attach_dmg(dmg: Path, mount: Path) -> None:
    # Some vendor DMGs carry a licence agreement. hdiutil reads the answer
    # from stdin, so feed an affirmative response for each prompt.
    subprocess.run(
        [
            "hdiutil",
            "attach",
            "-nobrowse",
            "-readonly",
            "-noverify",
            "-mountpoint",
            str(mount),
            str(dmg),
        ],
        input=b"y\n" * 20,
        check=True,
        capture_output=True,
    )


def detach_dmg(mount: Path) -> None:
    subprocess.run(
        ["hdiutil", "detach", str(mount), "-force"],
        check=False,
        capture_output=True,
    )


def expand_pkg(pkg: Path, destination: Path) -> None:
    run(["pkgutil", "--expand-full", str(pkg), str(destination)])


def extract_from_artifact(data: dict, artifact: Path, output: Path, work: Path, render: bool = True) -> tuple[Path, str | None, str | None]:
    installer = str(data.get("installer_type") or "pkg")
    if installer == "dmg":
        mount = work / "mount"
        mount.mkdir()
        attach_dmg(artifact, mount)
        try:
            app = find_app(mount, preferred_names(data))
            if not app:
                raise RuntimeError("no .app in dmg")
            actual = bundle_id_from_app(app)
            actual_team = team_id_from_app(app)
            if render:
                render_app_icon(app, output, work)
            return app, actual, actual_team
        finally:
            detach_dmg(mount)

    if installer == "zip":
        extracted = work / "zip"
        extracted.mkdir()
        run(["ditto", "-x", "-k", str(artifact), str(extracted)])
        app = find_app(extracted, preferred_names(data))
        if not app:
            raise RuntimeError("no .app in zip")
        actual = bundle_id_from_app(app)
        actual_team = team_id_from_app(app)
        if render:
            render_app_icon(app, output, work)
        return app, actual, actual_team

    if installer in ("tar_gz", "tar"):
        extracted = work / installer
        extracted.mkdir()
        if installer == "tar_gz":
            run(["tar", "-xzf", str(artifact), "-C", str(extracted)])
        else:
            run(["tar", "-xf", str(artifact), "-C", str(extracted)])
        app = find_app(extracted, preferred_names(data))
        if not app:
            raise RuntimeError(f"no .app in {installer}")
        actual = bundle_id_from_app(app)
        actual_team = team_id_from_app(app)
        if render:
            render_app_icon(app, output, work)
        return app, actual, actual_team

    if installer == "pkg":
        expanded = work / "pkg"
        expand_pkg(artifact, expanded)
        app = find_app(expanded, preferred_names(data))
        if not app:
            raise RuntimeError("no .app in pkg")
        actual = bundle_id_from_app(app)
        actual_team = team_id_from_app(app)
        if render:
            render_app_icon(app, output, work)
        return app, actual, actual_team

    if installer == "app_in_dmg_in_zip":
        extracted = work / "zip"
        extracted.mkdir()
        run(["ditto", "-x", "-k", str(artifact), str(extracted)])
        dmgs = sorted(extracted.rglob("*.dmg"))
        if not dmgs:
            raise RuntimeError("no .dmg in zip")
        mount = work / "mount"
        mount.mkdir()
        attach_dmg(dmgs[0], mount)
        try:
            app = find_app(mount, preferred_names(data))
            if not app:
                raise RuntimeError("no .app in dmg in zip")
            actual = bundle_id_from_app(app)
            actual_team = team_id_from_app(app)
            if render:
                render_app_icon(app, output, work)
            return app, actual, actual_team
        finally:
            detach_dmg(mount)

    if installer == "pkg_in_dmg_in_zip":
        extracted = work / "zip"
        extracted.mkdir()
        run(["ditto", "-x", "-k", str(artifact), str(extracted)])
        dmgs = sorted(extracted.rglob("*.dmg"))
        if not dmgs:
            raise RuntimeError("no .dmg in zip")
        mount = work / "mount"
        mount.mkdir()
        attach_dmg(dmgs[0], mount)
        try:
            packages = sorted(mount.rglob("*.pkg"))
            if not packages:
                raise RuntimeError("no .pkg in dmg in zip")
            expanded = work / "pkg"
            expand_pkg(packages[0], expanded)
            app = find_app(expanded, preferred_names(data))
            if not app:
                raise RuntimeError("no .app in pkg_in_dmg_in_zip")
            actual = bundle_id_from_app(app)
            actual_team = team_id_from_app(app)
            if render:
                render_app_icon(app, output, work)
            return app, actual, actual_team
        finally:
            detach_dmg(mount)

    if installer == "pkg_in_zip":
        extracted = work / "zip"
        extracted.mkdir()
        run(["ditto", "-x", "-k", str(artifact), str(extracted)])
        packages = sorted(extracted.rglob("*.pkg"))
        if not packages:
            raise RuntimeError("no .pkg in zip")
        expanded = work / "pkg"
        expand_pkg(packages[0], expanded)
        app = find_app(expanded, preferred_names(data))
        if not app:
            raise RuntimeError("no .app in pkg_in_zip")
        actual = bundle_id_from_app(app)
        actual_team = team_id_from_app(app)
        if render:
            render_app_icon(app, output, work)
        return app, actual, actual_team

    if installer == "pkg_in_dmg":
        mount = work / "mount"
        mount.mkdir()
        attach_dmg(artifact, mount)
        try:
            packages = sorted(mount.rglob("*.pkg"))
            if not packages:
                raise RuntimeError("no .pkg in dmg")
            expanded = work / "pkg"
            expand_pkg(packages[0], expanded)
            app = find_app(expanded, preferred_names(data))
            if not app:
                raise RuntimeError("no .app in pkg_in_dmg")
            actual = bundle_id_from_app(app)
            actual_team = team_id_from_app(app)
            if render:
                render_app_icon(app, output, work)
            return app, actual, actual_team
        finally:
            detach_dmg(mount)

    raise RuntimeError(f"unsupported installer type {installer}")


def fetch_one(path: Path, data: dict, force: bool, verify: bool = False) -> dict:
    app_id = str(data["id"])
    target = LOGOS / f"{app_id}.png"
    if verify:
        target = Path(tempfile.gettempdir()) / f"catalog-verify-{app_id}.png"
    elif target.exists() and not force:
        return {"id": app_id, "kind": "existing", "source": None}

    urls = data.get("download_url") or {}
    url = urls.get("universal") or urls.get("arm64") or urls.get("x86_64")

    if app_id in VENDOR_ONLY:
        vendor_url, kind = VENDOR_LOGOS[app_id]
        with tempfile.TemporaryDirectory(dir=WORK) as tmp:
            render_vendor_logo(vendor_url, kind, target, Path(tmp))
        return {"id": app_id, "kind": "vendor", "source": vendor_url}

    if not url:
        raise RuntimeError("no download URL")

    with tempfile.TemporaryDirectory(dir=WORK) as tmp_name:
        work = Path(tmp_name)
        artifact = work / f"{app_id}-artifact"
        try:
            download(str(url), artifact, data.get("download_headers") or {})
            app, actual, actual_team = extract_from_artifact(data, artifact, target, work, render=not verify)
            if verify:
                return {
                    "id": app_id,
                    "kind": "installer",
                    "source": str(url),
                    "expected_bundle_id": data.get("bundle_id"),
                    "actual_bundle_id": actual,
                    "expected_team_id": data.get("expected_team_id"),
                    "actual_team_id": actual_team,
                }
            if actual and actual != data.get("bundle_id"):
                text = set_top_level(path.read_text(), "bundle_id", actual)
                path.write_text(text)
                print(f"  bundle id {data.get('bundle_id')} -> {actual}", flush=True)
            if actual_team and data.get("expected_team_id") in ("", "TBD0000000"):
                text = set_top_level(path.read_text(), "expected_team_id", actual_team)
                path.write_text(text)
                print(f"  team id -> {actual_team}", flush=True)
            return {"id": app_id, "kind": "installer", "source": str(url)}
        except Exception:
            vendor = VENDOR_LOGOS.get(app_id)
            if not vendor:
                raise
            vendor_url, kind = vendor
            render_vendor_logo(vendor_url, kind, target, work)
            return {"id": app_id, "kind": "vendor", "source": vendor_url}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--only", help="comma-separated catalog ids")
    parser.add_argument("--skip", help="comma-separated catalog ids")
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--report", type=Path, default=SOURCES)
    parser.add_argument("--verify", action="store_true", help="download and compare bundle/team ids without changing files")
    parser.add_argument("--json-out", type=Path, help="write the verification report here")
    args = parser.parse_args(argv)

    LOGOS.mkdir(parents=True, exist_ok=True)
    WORK.mkdir(parents=True, exist_ok=True)

    only = set(filter(None, (args.only or "").split(",")))
    skip = set(filter(None, (args.skip or "").split(",")))
    entries = [(path, parse_toml(path.read_text())) for path in sorted(CATALOG.glob("*.toml"))]
    entries = [(path, data) for path, data in entries if not only or data["id"] in only]
    entries = [(path, data) for path, data in entries if data["id"] not in skip]

    results = []
    failures = []
    for index, (path, data) in enumerate(entries, 1):
        app_id = data["id"]
        print(f"[{index}/{len(entries)}] {app_id}", flush=True)
        try:
            if args.verify and not data.get("download_url"):
                continue
            result = fetch_one(path, data, args.force, verify=args.verify)
            if args.verify:
                results.append(result)
                continue
            if result["kind"] != "existing":
                result["sha256"] = sha256(LOGOS / f"{app_id}.png")
            results.append(result)
        except Exception as error:  # noqa: BLE001 - report and continue
            failures.append({"id": app_id, "error": str(error)[:300]})
            print(f"  failed: {error}", file=sys.stderr)

    if args.verify:
        mismatches = [
            r for r in results
            if r.get("actual_bundle_id") and r.get("actual_bundle_id") != r.get("expected_bundle_id")
        ]
        team_mismatches = [
            r for r in results
            if r.get("actual_team_id")
            and r.get("expected_team_id") not in (None, "", "TBD0000000")
            and r.get("actual_team_id") != r.get("expected_team_id")
        ]
        report = {
            "checked": len(results),
            "bundle_id_mismatches": mismatches,
            "team_id_mismatches": team_mismatches,
            "failures": failures,
        }
        if args.json_out:
            args.json_out.parent.mkdir(parents=True, exist_ok=True)
            args.json_out.write_text(json.dumps(report, indent=2) + "\n")
        print(f"checked {len(results)}; bundle mismatches {len(mismatches)}; team mismatches {len(team_mismatches)}; failures {len(failures)}")
        for item in mismatches:
            print(f"  bundle {item['id']}: {item['expected_bundle_id']} -> {item['actual_bundle_id']}")
        return 1 if (mismatches or team_mismatches) else 0

    existing = {}
    if args.report.exists():
        try:
            existing = json.loads(args.report.read_text())
        except json.JSONDecodeError:
            existing = {}
    for result in results:
        if result["kind"] != "existing":
            existing[result["id"]] = {
                "kind": result["kind"],
                "source": result["source"],
                "sha256": result["sha256"],
            }
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(dict(sorted(existing.items())), indent=2) + "\n")

    print(f"fetched {len(results) - sum(1 for r in results if r['kind'] == 'existing')} logo(s)")
    if failures:
        print(f"failed {len(failures)} app(s):", file=sys.stderr)
        for failure in failures:
            print(f"- {failure['id']}: {failure['error']}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
