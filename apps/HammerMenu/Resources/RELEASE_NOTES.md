# Hammer Control 0.4.6

### Fleet Actions

- The agent fetches approved Fleet Actions after each report.
- Health checks report back immediately.
- Update Hammer Control downloads the signed Enterprise package, verifies the SHA-256 and installs it.
- The control plane only offers the two actions the agent can run today.

### Updater

- The Enterprise sidebar shows the current and target version before you press update.
- The refresh action checks for a release and reports the result.
- A newer package is accepted when the control plane header lags behind the cached download.
- An older package now says to retry instead of failing with a version mismatch.
