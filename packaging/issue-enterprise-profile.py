#!/usr/bin/env python3
"""Build the managed profile for an enterprise Hammer Control POC.

The profile is the production deployment path. It carries the signed license,
the API origin and the ingest token, so the Mac app and the report agent read
them from the root-owned managed preferences domain.

Example:
    python3 packaging/issue-enterprise-profile.py \
        --license build/enterprise.license \
        --organization "Acme" \
        --control-plane-url https://api.hammercontrol.com \
        --ingest-token hc_... \
        --catalog-url https://api.hammercontrol.com/v1/catalogs/env_... \
        --output build/HammerControl-Enterprise.mobileconfig
"""

import argparse
import json
import plistlib
import re
import sys
import uuid
from pathlib import Path
from urllib.parse import urlparse

DOMAIN = "com.helloworldpc.hammer-control.enterprise"


def slugify(value: str) -> str:
    slug = re.sub(r"[^a-z0-9]+", "-", value.lower()).strip("-")
    return slug or "organization"


def https_or_localhost(value: str, field: str) -> str:
    trimmed = value.strip().rstrip("/")
    parsed = urlparse(trimmed)

    if parsed.scheme == "https":
        return trimmed
    if parsed.scheme == "http" and parsed.hostname in {"localhost", "127.0.0.1"}:
        return trimmed

    raise SystemExit(f"{field} must use https, or http on localhost: {value}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--license", required=True, help="Signed enterprise license JSON")
    parser.add_argument("--organization", required=True, help="Display name for the profile")
    parser.add_argument(
        "--control-plane-url",
        default="https://api.hammercontrol.com",
        help="API origin the app and report agent use",
    )
    parser.add_argument("--ingest-token", required=True, help="Ingest token for the environment")
    parser.add_argument("--catalog-url", default="", help="Signed catalog URL for the environment")
    parser.add_argument("--check-interval-hours", type=int, default=4)
    parser.add_argument("--deferrals", type=int, default=3)
    parser.add_argument("--deadline-days", type=int, default=5)
    parser.add_argument(
        "--output",
        default="build/HammerControl-Enterprise.mobileconfig",
    )
    args = parser.parse_args()

    license_path = Path(args.license)
    if not license_path.exists():
        raise SystemExit(f"license not found: {license_path}")

    license = json.loads(license_path.read_text())
    for field in ("organization", "plan", "features", "issued_at", "expires_at", "signature"):
        if field not in license:
            raise SystemExit(f"license is missing {field}")

    if license["plan"] not in {"fleet", "enterprise"}:
        raise SystemExit(f"license plan is not fleet or enterprise: {license['plan']}")

    control_plane_url = https_or_localhost(args.control_plane_url, "control-plane-url")
    catalog_url = (
        https_or_localhost(args.catalog_url, "catalog-url") if args.catalog_url.strip() else ""
    )
    token = args.ingest_token.strip()
    if not token:
        raise SystemExit("ingest-token is empty")

    slug = slugify(args.organization)
    identifier = f"{DOMAIN}.enterprise.{slug}"

    payload = {
        "PayloadType": DOMAIN,
        "PayloadIdentifier": identifier,
        "PayloadUUID": str(uuid.uuid4()),
        "PayloadDisplayName": f"{args.organization}: Enterprise",
        "PayloadVersion": 1,
        "control_plane_url": control_plane_url,
        "ingest_token": token,
        "check_interval_hours": args.check_interval_hours,
        "deferrals": args.deferrals,
        "deadline_days": args.deadline_days,
        "enterprise_license": json.dumps(license, separators=(",", ":")),
    }

    if catalog_url:
        payload["catalog_url"] = catalog_url

    manifest = {
        "PayloadContent": [payload],
        "PayloadDisplayName": f"{args.organization} Hammer Control",
        "PayloadIdentifier": identifier,
        "PayloadType": "Configuration",
        "PayloadUUID": str(uuid.uuid4()),
        "PayloadVersion": 1,
    }

    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_bytes(plistlib.dumps(manifest, fmt=plistlib.FMT_XML))
    output.chmod(0o600)

    print(f"Wrote {output}")
    print(f"Organization: {args.organization}")
    print(f"Plan: {license['plan']}")
    print(f"API: {control_plane_url}")
    print(f"Catalog: {catalog_url or 'platform default'}")
    print("")
    print("Install it on the POC Mac:")
    print(f"  sudo profiles install -path {output}")
    print("")
    print("This profile contains the ingest token and the license. Keep it private.")

    return 0


if __name__ == "__main__":
    sys.exit(main())
