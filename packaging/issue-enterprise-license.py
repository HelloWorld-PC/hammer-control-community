#!/usr/bin/env python3
"""Issue a signed Hammer Control enterprise license.

The private key is never committed. By default it is read from
~/.hammer-control/license-private.pem or HAMMER_LICENSE_PRIVATE_KEY.

Example:
    python3 packaging/issue-enterprise-license.py \
        --organization "Acme" \
        --plan enterprise \
        --days 365 \
        --output build/enterprise.license
"""

import argparse
import base64
import json
import os
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime, timedelta, timezone
from pathlib import Path

DEFAULT_FEATURES = ",".join(
    [
        "control_plane",
        "fleet_reporting",
        "evidence",
        "integrations",
        "identity",
        "audit",
        "enterprise_modules",
    ]
)


def openssl_binary() -> str:
    configured = os.environ.get("OPENSSL")
    if configured:
        return configured

    homebrew = "/opt/homebrew/bin/openssl"
    if Path(homebrew).exists():
        return homebrew

    found = shutil.which("openssl")
    if found is None:
        raise SystemExit("openssl not found. Set OPENSSL to an OpenSSL 3+ binary.")

    return found


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--organization", required=True)
    parser.add_argument("--plan", default="enterprise", choices=["fleet", "enterprise"])
    parser.add_argument("--features", default=DEFAULT_FEATURES)
    parser.add_argument("--days", type=int, default=365)
    parser.add_argument("--output", default="build/enterprise.license")
    parser.add_argument(
        "--private-key",
        default=os.environ.get(
            "HAMMER_LICENSE_PRIVATE_KEY",
            str(Path.home() / ".hammer-control" / "license-private.pem"),
        ),
    )
    args = parser.parse_args()

    key_path = Path(args.private_key).expanduser()
    if not key_path.exists():
        raise SystemExit(f"private key not found: {key_path}")

    now = datetime.now(timezone.utc).replace(microsecond=0)
    expires = now + timedelta(days=args.days)
    issued_at = now.isoformat().replace("+00:00", "Z")
    expires_at = expires.isoformat().replace("+00:00", "Z")
    features = [item.strip() for item in args.features.split(",") if item.strip()]

    payload = "|".join(
        ["v1", args.organization, args.plan, ",".join(features), issued_at, expires_at]
    )

    openssl = openssl_binary()

    # pkeyutl -rawin needs a seekable input to size the one-shot payload. A
    # pipe fails with "unable to determine file size", so sign a temp file.
    with tempfile.NamedTemporaryFile(prefix="hammer-license-", delete=False) as payload_file:
        payload_file.write(payload.encode())
        payload_path = Path(payload_file.name)

    try:
        signature = subprocess.check_output(
            [
                openssl,
                "pkeyutl",
                "-sign",
                "-inkey",
                str(key_path),
                "-rawin",
                "-in",
                str(payload_path),
            ],
        )
    finally:
        payload_path.unlink(missing_ok=True)

    public_key_der = subprocess.check_output(
        [openssl, "pkey", "-in", str(key_path), "-pubout", "-outform", "DER"]
    )
    public_key = base64.b64encode(public_key_der[-32:]).decode()

    license = {
        "organization": args.organization,
        "plan": args.plan,
        "features": features,
        "issued_at": issued_at,
        "expires_at": expires_at,
        "signature": base64.b64encode(signature).decode(),
    }

    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(license, indent=2) + "\n")

    print(f"Wrote {output}")
    print(f"Organization: {args.organization}")
    print(f"Plan: {args.plan}")
    print(f"Expires: {expires_at}")
    print(f"Public key: {public_key}")
    print("")
    print("For local testing, copy it to:")
    print(f"  {Path.home()}/Library/Application Support/hammer-control-enterprise/enterprise.license")
    print("For a managed fleet, put the JSON in the enterprise_license key of the")
    print("managed profile.")

    return 0


if __name__ == "__main__":
    sys.exit(main())
