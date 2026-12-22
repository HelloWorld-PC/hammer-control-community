# Third-party notices

## swiftDialog

Hammer Control bundles a private copy of swiftDialog so the open engine can ask
the user for update decisions without a separate installation.

- Project: https://github.com/swiftDialog/swiftDialog
- Version: 2.5.6
- Licence: MIT
- Copyright: Commonwealth Scientific and Industrial Research Organisation
  (CSIRO) and contributors

The bundled app is installed at
`/Library/Application Support/Hammer Control Community` or `... Enterprise` and is used only by the
`hammer-control` LaunchAgent and the menu bar app. It is not registered as a
separate user-facing application.

## pq-doctor

Hammer Control bundles a private universal copy of pq-doctor so the scheduled
post-quantum scan does not require Homebrew or a separate installation.

- Project: https://github.com/fakiolinho/pq-doctor
- Version: 0.29.0
- Licence: MIT
- Copyright: Marios Fakiolas and pq-doctor contributors
- macOS arm64 SHA-256: `046dee406e66e0323e619de7481cf345db04d17e895137cbf3e67e771edc4db3`
- macOS x86_64 SHA-256: `b0223eca0615882c552ae83fb4a8141788dd66f06e1d0f9aa32a09c9def442f8`

The bundled binary is installed at
`/usr/local/libexec/hammer-control-community/pq-doctor` or
`/usr/local/libexec/hammer-control-enterprise/pq-doctor` and is used only by the
scheduled `pq-report` command and the menu bar check-now action.
