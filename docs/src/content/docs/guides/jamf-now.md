---
title: Jamf Now setup
description: Connect APNs, enroll a Mac, and deliver the hammer-control profile and app with Jamf Now Blueprints.
---

Jamf Now is the small-business MDM, not Jamf Pro. It has **Blueprints** instead of Configuration Profiles, and custom profiles and custom apps are added to a blueprint.

This page is the Jamf Now path from an empty account to a Mac running `hammer-control plan`.

:::tip[Verified]
The APNs → enrollment → Default blueprint → profile path was verified on macOS: `doctor` reported 7 ok / 0 fail and `plan` loaded the release catalog from `catalog_url` with no flags.
:::

:::note[Free Apple ID vs paid Developer Program]
APNs and device enrollment need only a **free Apple ID**. The pkg is already Developer ID signed and notarized, so Jamf Now can deliver it without a Developer Program account on your side.
:::

## What you need

- A Jamf Now account (the free plan supports up to three devices).
- A shared organisational Apple ID, for example `mdm@yourcompany.com`. Use the same account for APNs and, later, the Developer Program.
- A Mac you can enroll.
- The signed and notarized Enterprise pkg from the control plane, **Settings, Add a MacBook**.

## 1. Create the shared Apple ID

1. Create or confirm a shared IT mailbox, for example `mdm@yourcompany.com`.
2. Go to [appleid.apple.com/account](https://appleid.apple.com/account) and create the Apple ID with that email.
3. Enable two-factor authentication with a shared IT phone number.
4. Store the password and recovery key in the team password manager.

Do not use a personal iCloud Apple ID. The account owns the MDM push certificate and must be renewable for years.

## 2. Connect APNs

1. In Jamf Now, open **Apple Services → APNs** (or click **Connect to APNs** on the empty Devices page).
2. Sign in with the shared Apple ID.
3. Follow the wizard:
   - Jamf Now may create the MDM push certificate directly, or
   - it may ask for a CSR. Download the CSR, go to [identity.apple.com/pushcert](https://identity.apple.com/pushcert), sign in with the same Apple ID, create the certificate, download the `.pem`, and upload it back to Jamf Now.
4. When it succeeds, **APNs** is green and the Devices page offers enrollment.

The push certificate is free and must be renewed annually with the same Apple ID. Record the renewal date in your runbook.

## 3. Enroll the Mac

1. In Jamf Now, open **Devices → Add Device**, or **Settings → Open Enrollment**.
2. Open the enrollment link on the Mac.
3. Install the MDM profile:
   - **System Settings → General → Device Management**, or
   - **System Settings → Privacy & Security → Profiles**.
4. Approve the management prompt.
5. The Mac appears under **Devices**.

## 4. Create the custom profile

The Enterprise engine reads `com.helloworldpc.hammer-control.enterprise` from `/Library/Managed Preferences/com.helloworldpc.hammer-control.enterprise.plist`. The profile sets the release catalog URL. Community uses `com.helloworldpc.hammer-control.community` instead.

Create a `.mobileconfig` on your Mac:

```sh
U1=$(uuidgen); U2=$(uuidgen)
cat > /tmp/hammer-control.mobileconfig <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>PayloadContent</key>
  <array>
    <dict>
      <key>PayloadType</key><string>com.helloworldpc.hammer-control.enterprise</string>
      <key>PayloadIdentifier</key><string>com.helloworldpc.hammer-control.enterprise.policy</string>
      <key>PayloadUUID</key><string>$U1</string>
      <key>PayloadVersion</key><integer>1</integer>
      <key>catalog_url</key>
      <string>https://github.com/HelloWorld-PC/hammer-control-community/releases/latest/download/catalog.json</string>
    </dict>
  </array>
  <key>PayloadDisplayName</key><string>hammer-control policy</string>
  <key>PayloadIdentifier</key><string>com.helloworldpc.hammer-control.enterprise.profile</string>
  <key>PayloadType</key><string>Configuration</string>
  <key>PayloadUUID</key><string>$U2</string>
  <key>PayloadVersion</key><integer>1</integer>
</dict>
</plist>
EOF
```

You can add the policy keys from [Managed profile](/guides/profile/) to the same dictionary.

## 5. Create the Blueprint

1. Open **Blueprints** and create a new blueprint (or edit the default).
2. Add **Custom Profile** and upload `/tmp/hammer-control.mobileconfig`.
3. Add **Custom App** and upload the signed and notarized pkg. Add the Enterprise icon so Jamf Now shows the app instead of the generic package.
4. Assign the blueprint to the Mac.
5. Save.

The profile is delivered on the next check-in. You can force a check-in from the device details in Jamf Now.

## 6. Verify on the Mac

```sh
ls -l "/Library/Managed Preferences/com.helloworldpc.hammer-control.enterprise.plist"
plutil -p "/Library/Managed Preferences/com.helloworldpc.hammer-control.enterprise.plist"

/usr/local/bin/hammer-control-enterprise doctor
/usr/local/bin/hammer-control-enterprise plan
```

`plan` without `--catalog` must use the profile URL and print the app table. `doctor` should show the profile as installed.

For a manual test without the pkg, use the release binary from the tarball:

```sh
cd /tmp
curl -LO https://github.com/HelloWorld-PC/hammer-control-community/releases/download/v0.4.11/hammer-control-v0.4.11-macos-universal.tar.gz
tar xzf hammer-control-v0.4.11-macos-universal.tar.gz
./hammer-control plan
```

The release binary embeds the release catalog key, so it accepts the release-signed catalog.

## 7. What is free, what is paid

| Capability | Needs |
| --- | --- |
| APNs push certificate | Free Apple ID |
| Jamf Now enrollment and Blueprints | Jamf Now account |
| Custom profile delivery | Jamf Now |
| User-mode installs (`--user-mode`) | Release binary, no helper |
| Signed engine/helper, root installs, notarized pkg | Paid Apple Developer Program (`#33`) |

## Troubleshooting

**The Connect to APNs screen does not change after signing in.**
Check **Apple Services → APNs** for a status or error. Complete the push-certificate step; refresh Jamf Now.

**The Mac does not appear under Devices.**
The MDM profile was not installed or approved. Re-open the enrollment link and check **System Settings → General → Device Management**.

**`/Library/Managed Preferences/com.helloworldpc.hammer-control.enterprise.plist` is missing.**
The blueprint is not assigned, or the device has not checked in. Assign the blueprint and force a check-in.

**`plan` says `catalog not found: catalog`.**
The profile was not read; `plan` fell back to the `catalog` directory. Confirm the profile path and domain, or pass `--catalog` explicitly.

**`catalog signature does not match any trusted key`.**
You are using the development catalog or a binary without the release key. Use the release binary and the release-asset `catalog.json`.

**`helper: not running` in `doctor`.**
The release pkg is signed and notarized. Use `--user-mode` for dmg/zip apps when you do not want the helper.

**The custom app upload is rejected or Gatekeeper blocks the pkg.**
The Enterprise pkg is Developer ID signed and notarized, so Jamf Now can upload and deploy it.

## Next

- [Managed profile](/guides/profile/) for every policy key.
- [No-root mode](/guides/no-root/) for the helper-free install path.
- [Jamf deployment](/guides/jamf/) for the Jamf Pro path.
- [Release key ceremony](/guides/release-key/) for the signed catalog.
