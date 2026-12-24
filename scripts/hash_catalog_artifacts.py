#!/usr/bin/env python3
"""Pin SHA-256 digests for catalog download URLs.

Downloads each artifact listed in a catalog entry's ``[download_url]`` table and
writes ``sha256_arm64``, ``sha256_x86_64`` or ``sha256_universal`` next to it.
Only entries without a pinned digest are processed unless ``--force`` is given.

Run locally; the hashes are committed with the catalog.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "catalog"
ARCHES = ("arm64", "x86_64", "universal")
HASH_FIELD = {
    "arm64": "sha256_arm64",
    "x86_64": "sha256_x86_64",
    "universal": "sha256_universal",
}


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def download(url: str, destination: Path, headers: dict[str, str] | None = None) -> None:
    command = [
        "curl",
        "-fsSL",
        "--http1.1",
        "--retry",
        "3",
        "--connect-timeout",
        "20",
        "--max-time",
        "3600",
        "-A",
        "hammer-control-catalog/1",
    ]
    for name, value in (headers or {}).items():
        command.extend(["-H", f"{name}: {value}"])
    command.extend(["-o", str(destination), url])
    subprocess.run(command, check=True)


def top_level(text: str, key: str) -> str | None:
    match = re.search(rf'^{re.escape(key)} = "([^"]*)"', text, re.MULTILINE)
    return match.group(1) if match else None


def download_urls(text: str) -> dict[str, str]:
    section = text.split("[download_url]", 1)
    if len(section) != 2:
        return {}
    body = section[1].split("\n[", 1)[0]
    urls: dict[str, str] = {}
    for arch in ARCHES:
        match = re.search(rf'^{arch} = "([^"]+)"', body, re.MULTILINE)
        if match:
            urls[arch] = match.group(1)
    return urls


def download_headers(text: str) -> dict[str, str]:
    section = text.split("[download_headers]", 1)
    if len(section) != 2:
        return {}
    body = section[1].split("\n[", 1)[0]
    headers: dict[str, str] = {}
    for line in body.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        match = re.match(r'^([A-Za-z0-9-]+)\s*=\s*"(.*)"\s*$', line)
        if match:
            headers[match.group(1)] = match.group(2)
    return headers


def has_digest(text: str) -> bool:
    return any(re.search(rf'^{field} = ', text, re.MULTILINE) for field in HASH_FIELD.values())


def remove_hashes(text: str) -> str:
    for field in HASH_FIELD.values():
        text = re.sub(rf"^{re.escape(field)} = \"[^\"]*\"\n?", "", text, flags=re.MULTILINE)
    return re.sub(r"\n{3,}", "\n\n", text)


def insert_hashes(text: str, hashes: dict[str, str]) -> str:
    text = remove_hashes(text)
    block = "\n".join(f'{HASH_FIELD[arch]} = "{value}"' for arch, value in hashes.items())
    marker = "\n[download_url]"
    if marker in text:
        before, after = text.split(marker, 1)
        return f"{before.rstrip()}\n\n{block}\n{marker}{after}"

    return f"{text.rstrip()}\n\n{block}\n"


def hash_entry(path: Path, force: bool) -> dict:
    text = path.read_text()
    app_id = top_level(text, "id") or path.stem
    if has_digest(text) and not force:
        return {"id": app_id, "status": "existing"}
    if top_level(text, "managed_by"):
        return {"id": app_id, "status": "managed"}

    urls = download_urls(text)
    if not urls:
        return {"id": app_id, "status": "no_urls"}
    headers = download_headers(text)

    hashes: dict[str, str] = {}
    with tempfile.TemporaryDirectory() as tmp:
        for arch, url in urls.items():
            destination = Path(tmp) / "artifact"
            try:
                download(url, destination, headers)
                hashes[arch] = sha256_file(destination)
            except subprocess.CalledProcessError as error:
                return {"id": app_id, "status": "failed", "error": f"{arch}: {error}"}

    path.write_text(insert_hashes(text, hashes))
    return {"id": app_id, "status": "hashed", "hashes": hashes}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--only", help="comma-separated catalog ids")
    parser.add_argument("--skip", help="comma-separated catalog ids")
    parser.add_argument("--force", action="store_true", help="rehash entries that already have a digest")
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--json-out", type=Path)
    args = parser.parse_args(argv)

    only = set(filter(None, (args.only or "").split(",")))
    skip = set(filter(None, (args.skip or "").split(",")))
    paths = [
        path
        for path in sorted(CATALOG.glob("*.toml"))
        if (not only or path.stem in only) and path.stem not in skip
    ]

    results = []
    with ThreadPoolExecutor(max_workers=max(1, args.workers)) as pool:
        futures = {pool.submit(hash_entry, path, args.force): path for path in paths}
        for future in as_completed(futures):
            path = futures[future]
            try:
                result = future.result()
            except Exception as error:  # noqa: BLE001 - report and continue
                result = {"id": path.stem, "status": "failed", "error": str(error)[:300]}
            results.append(result)
            print(f"{result['status']:<9} {result['id']}", flush=True)

    failures = [result for result in results if result["status"] == "failed"]
    hashed = [result for result in results if result["status"] == "hashed"]
    report = {
        "hashed": len(hashed),
        "existing": sum(1 for result in results if result["status"] == "existing"),
        "managed": sum(1 for result in results if result["status"] == "managed"),
        "failures": failures,
    }
    if args.json_out:
        args.json_out.write_text(json.dumps(report, indent=2) + "\n")
    print(f"hashed {len(hashed)}; failures {len(failures)}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
