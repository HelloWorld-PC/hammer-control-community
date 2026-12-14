# Security testing

This is the checklist for the menu bar app, the pkg and the org connection.

## Threat model

- A malicious or corrupted update pkg.
- A MITM on the update manifest or pkg download.
- A local user trying to make the app run a different engine.
- A tampered deferral or state file.
- A leaked ingest token.
- An over-privileged helper.
- A compromised update channel.

The app is not sandboxed. It must launch the engine and read local state. The
helper is the only root component and checks the caller's code signature.

## Build and signature

```sh
codesign --verify --deep --strict --verbose=2 "build/Hammer Control Community.app"
codesign -dv --verbose=4 "build/Hammer Control Community.app" 2>&1 | rg 'Identifier|TeamIdentifier|Runtime'
pkgutil --check-signature build/HammerControl-Community-0.3.5.pkg
spctl --assess --type install -vv build/HammerControl-Community-0.3.5.pkg
xcrun stapler validate build/HammerControl-Community-0.3.5.pkg
```

Expected:

- app identifier `com.helloworldpc.hammer-control`
- team `PU4229499S`
- hardened runtime
- pkg signed by Developer ID Installer and notarized
- no `com.apple.security.get-task-allow` entitlement

## Pkg payload

```sh
pkgutil --payload-files build/HammerControl-Community-0.3.5.pkg
```

Confirm exactly one app, one engine, one helper, two launchd jobs and the
private Dialog.app. No user-writable root configuration.

## Helper

```sh
hammer-control doctor
launchctl print system/com.helloworldpc.hammer-control.helper
ls -lde /var/run/hammer-control /var/run/hammer-control/helper.sock
```

- socket owned by root, mode 0666 but peer credentials are checked
- peer must be the signed engine identifier and team
- staging under `/var/run/hammer-control` is root-only
- a non-engine process is refused

## Update security matrix

| Test | Expected |
| --- | --- |
| Correct pkg and SHA-256 | Installer opens |
| Tampered pkg, matching manifest | SHA-256 mismatch, refused |
| Pkg signed by another team | Team mismatch, refused |
| Unsigned or ad-hoc pkg | `spctl` refusal |
| Manifest downgrade | App shows no update |
| Replayed old manifest | No downgrade |
| HTTP manifest | Not accepted in production |
| Missing notes or version | Update UI falls back or refuses |

The app never installs silently. Installer asks for the administrator password.

## Deferral state

```sh
ls -l ~/Library/Application\ Support/hammer-control/state.json
hammer-control defer --app slack --for 1h
```

- the state file is owned by the user and not world-writable
- writes are atomic
- the deferral cap and deadline are enforced
- a malformed state file is an error, not a silent reset

## Org reporting

- `control_plane_url` and `ingest_token` come from the root-owned profile.
- the token is scoped to one environment and the `patch` module.
- revoke the token and confirm the next report fails with 401.
- the report contains a hashed `machine_id`, hostname, OS, model, serial,
  engine version, pending updates, managed apps and app history.
- the report contains no user name, home path or installed-app inventory.
- check one report with `tcpdump`, Little Snitch or a local test server.

## Network

The app should only contact:

- GitHub for update checks when enabled
- the configured control plane when the user opens Dashboard
- Apple services used by the system for signing and notarization checks

The engine report agent contacts the configured control plane only.

Use `nettop` or Little Snitch while testing:

```sh
nettop -p HammerMenu
```

## Test matrix

1. Local `swift run` with demo mode and a fake state.
2. Ad-hoc pkg on a test Mac.
3. Signed and notarized pkg on a clean Mac.
4. Test org and Test environment with a scoped token.
5. Tampered update and revoked token.
6. Two-Mac pilot over 48 hours.

Record the app version, engine version, pkg SHA-256, macOS version and org
environment for each run.
