#!/usr/bin/env python3
"""Run the remaining top-500 catalog batches, 10 apps at a time.

Designed to run unattended (nohup) from the repository worktree. It stops when
no candidate drafts remain or the catalog reaches 500 entries.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "catalog"
DRAFTS = Path("/tmp/top5002-drafts")
ORDERED = Path("/tmp/top5002-ordered.json")
FAILED = Path("/tmp/top500-failed.json")
LOG = Path.home() / "Library/Logs/hammer-control/top500-run.log"
KEY = Path.home() / ".config/hammer-control/catalog/catalog.key"
BATCH_SIZE = 10
SKIP = {"macfuse"}


def log(message: str) -> None:
    stamp = time.strftime("%Y-%m-%d %H:%M:%S")
    line = f"[{stamp}] {message}"
    print(line, flush=True)


def run(command: list[str], cwd: Path = ROOT, env: dict | None = None) -> subprocess.CompletedProcess:
    result = subprocess.run(
        command,
        cwd=cwd,
        env={**os.environ, **(env or {})},
        capture_output=True,
        text=True,
    )
    if result.stdout.strip():
        log(result.stdout.strip()[-4000:])
    if result.stderr.strip():
        log(result.stderr.strip()[-4000:])
    return result


def load_failed() -> set[str]:
    if FAILED.exists():
        try:
            return set(json.loads(FAILED.read_text()))
        except json.JSONDecodeError:
            pass
    return set()


def save_failed(values: set[str]) -> None:
    FAILED.write_text(json.dumps(sorted(values), indent=2) + "\n")


def git_clean() -> bool:
    result = run(["git", "status", "--porcelain"])
    return not result.stdout.strip()


def catalog_ids() -> set[str]:
    return {path.stem for path in CATALOG.glob("*.toml")}


def batch(ids: list[str]) -> None:
    for app_id in ids:
        shutil.copy(DRAFTS / f"{app_id}.toml", CATALOG / f"{app_id}.toml")

    joined = ",".join(ids)
    result = run(["python3", "scripts/enrich_catalog_metadata.py", "--ids", joined])
    if result.returncode != 0:
        raise RuntimeError("metadata enrichment failed")

    result = run(
        [
            "python3",
            "scripts/fetch_catalog_logos.py",
            "--only",
            joined,
            "--force",
            "--report",
            "scripts/logo-sources.json",
        ]
    )
    if result.returncode != 0:
        raise RuntimeError("official icon fetch failed")

    run(["python3", "scripts/catalog_logos.py", "update-hashes"])

    with tempfile.TemporaryDirectory() as tmp:
        temp = Path(tmp)
        for app_id in ids:
            shutil.copy(CATALOG / f"{app_id}.toml", temp / f"{app_id}.toml")
        build = run(
            [
                "cargo",
                "run",
                "-q",
                "-p",
                "hammer-control",
                "--",
                "catalog",
                "build",
                str(temp),
                "--out",
                str(temp / "catalog.json"),
                "--key",
                str(KEY),
            ]
        )
        if build.returncode != 0:
            raise RuntimeError("batch catalog build failed")
        check = run(
            [
                "cargo",
                "run",
                "-q",
                "-p",
                "hammer-control",
                "--",
                "check",
                "--catalog",
                str(temp / "catalog.json"),
                "--catalog-key",
                str(ROOT / "catalog/catalog.pub"),
            ]
        )
        if check.returncode != 0 or "0 error(s)" not in check.stdout:
            raise RuntimeError("batch check failed")

    run(["python3", "scripts/finalize_catalog_batch.py", "--ids", joined])
    build = run(
        [
            "cargo",
            "run",
            "-q",
            "-p",
            "hammer-control",
            "--",
            "catalog",
            "build",
            "catalog",
            "--out",
            "catalog/catalog.json",
            "--key",
            str(KEY),
        ]
    )
    if build.returncode != 0:
        raise RuntimeError("full catalog build failed")
    verify = run(
        [
            "cargo",
            "run",
            "-q",
            "-p",
            "hammer-control",
            "--",
            "catalog",
            "verify",
            "catalog/catalog.json",
            "--key",
            "catalog/catalog.pub",
        ]
    )
    if verify.returncode != 0:
        raise RuntimeError("catalog verify failed")

    lint = run(
        [
            "cargo",
            "run",
            "-q",
            "-p",
            "hammer-control",
            "--",
            "catalog",
            "lint",
            "catalog",
        ]
    )
    if lint.returncode != 0:
        raise RuntimeError("catalog lint failed")

    run(
        [
            "python3",
            "scripts/installomator_coverage.py",
            "--labels-dir",
            "/tmp/Installomator-main/fragments/labels",
            "--casks-json",
            "/tmp/casks.json",
            "--analytics-json",
            "/tmp/brew365.json",
            "--state",
            "coverage/installomator.json",
            "--update-homebrew-map",
            "--no-network",
            "--quiet",
        ]
    )

    count = len(catalog_ids())
    number = max(1, (count - 128) // BATCH_SIZE + 1)
    run(["git", "add", "-A"])
    commit = run(
        [
            "git",
            "commit",
            "-m",
            f"feat(catalog): add top-500 batch {number}",
            "-m",
            "Automated 10-app batch with official icons, metadata, hashes and verification stamps.",
        ]
    )
    if commit.returncode != 0:
        raise RuntimeError("commit failed")
    push = run(["git", "push"])
    if push.returncode != 0:
        raise RuntimeError("push failed")
    log(f"batch {number} pushed: {joined}")


def main() -> int:
    LOG.parent.mkdir(parents=True, exist_ok=True)
    if not git_clean():
        log("worktree is not clean; refusing to run")
        return 1
    if not KEY.exists():
        log(f"catalog key not found: {KEY}")
        return 1

    ordered = json.loads(ORDERED.read_text())
    failed = load_failed()
    log(f"runner start; candidates={len(ordered)} failed={len(failed)}")

    while True:
        if len(catalog_ids()) >= 500:
            log("catalog reached 500 apps; stopping")
            return 0
        present = catalog_ids()
        pending = [
            row[1]
            for row in ordered
            if row[1] not in present and row[1] not in failed and row[1] not in SKIP
        ]
        if not pending:
            log("no candidate drafts left; stopping")
            return 0
        ids = pending[:BATCH_SIZE]
        log(f"starting batch: {ids}")
        try:
            batch(ids)
        except Exception as error:  # noqa: BLE001 - keep the overnight run alive
            log(f"batch failed: {error}")
            failed.update(ids)
            save_failed(failed)
            for app_id in ids:
                path = CATALOG / f"{app_id}.toml"
                if path.exists():
                    path.unlink()
            run(["git", "checkout", "--", "catalog", "coverage", "scripts"])
            run(["git", "clean", "-fd", "catalog", "coverage"])
            time.sleep(30)
        else:
            failed.difference_update(ids)
            save_failed(failed)
            time.sleep(10)


if __name__ == "__main__":
    sys.exit(main())
