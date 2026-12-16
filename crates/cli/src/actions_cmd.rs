//! Fetch approved Fleet Actions after a report and post their result.
//!
//! The control plane never connects to a Mac. The agent asks for work on its
//! next check-in, so this runs after a successful report.

use std::time::Duration;

use hammer_control_core::Result;
use serde::Deserialize;
use serde_json::{json, Value};

#[derive(Debug, Deserialize)]
struct ActionEnvelope {
    #[serde(default)]
    actions: Vec<FleetAction>,
}

#[derive(Debug, Deserialize)]
struct FleetAction {
    id: String,
    kind: String,
}

/// Fetch due actions and run them. A failure here never fails the report that
/// already succeeded.
pub async fn run_due(base: &str, token: &str, machine_id: &str) -> Result<()> {
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(90))
        .user_agent(format!("hammer-control/{}", env!("CARGO_PKG_VERSION")))
        .build()
        .map_err(|error| format!("HTTP client: {error}"))?;

    let response = client
        .get(format!("{base}/v1/actions"))
        .query(&[("machine_id", machine_id)])
        .bearer_auth(token.trim())
        .send()
        .await
        .map_err(|error| format!("fleet actions request: {error}"))?;

    if !response.status().is_success() {
        return Err(format!("fleet actions returned {}", response.status()).into());
    }

    let envelope: ActionEnvelope = response
        .json()
        .await
        .map_err(|error| format!("fleet actions response: {error}"))?;

    for action in envelope.actions {
        if action.kind.trim().is_empty() {
            continue;
        }

        post_result(
            &client,
            base,
            token,
            machine_id,
            &action.id,
            "running",
            json!({}),
        )
        .await?;

        let (succeeded, result) = execute(&client, base, token, &action).await;
        let status = if succeeded { "succeeded" } else { "failed" };

        post_result(&client, base, token, machine_id, &action.id, status, result).await?;
    }

    Ok(())
}

async fn post_result(
    client: &reqwest::Client,
    base: &str,
    token: &str,
    machine_id: &str,
    action_id: &str,
    status: &str,
    result: Value,
) -> Result<()> {
    let response = client
        .post(format!("{base}/v1/actions/{action_id}/result"))
        .bearer_auth(token.trim())
        .json(&json!({
            "machine_id": machine_id,
            "status": status,
            "result": result,
        }))
        .send()
        .await
        .map_err(|error| format!("fleet action result request: {error}"))?;

    if !response.status().is_success() {
        return Err(format!(
            "fleet action result for {action_id} returned {}",
            response.status()
        )
        .into());
    }

    Ok(())
}

async fn execute(
    client: &reqwest::Client,
    base: &str,
    token: &str,
    action: &FleetAction,
) -> (bool, Value) {
    match action.kind.as_str() {
        "health.check" => (
            true,
            json!({
                "message": "Agent is online and reporting.",
                "engine_version": env!("CARGO_PKG_VERSION"),
            }),
        ),
        "hammer.update" => install_enterprise(client, base, token).await,
        other => (
            false,
            json!({
                "message": format!(
                    "This agent cannot run {other} yet. Update the agent and try again."
                ),
            }),
        ),
    }
}

/// Download the signed Enterprise package through the control plane, verify its
/// SHA-256 and hand it to Installer. The report agent runs as root.
async fn install_enterprise(client: &reqwest::Client, base: &str, token: &str) -> (bool, Value) {
    let response = match client
        .get(format!("{base}/v1/downloads/macos/enterprise"))
        .bearer_auth(token.trim())
        .send()
        .await
    {
        Ok(response) => response,
        Err(error) => {
            return (
                false,
                json!({ "message": format!("Enterprise download failed: {error}") }),
            )
        }
    };

    if !response.status().is_success() {
        return (
            false,
            json!({ "message": format!("Enterprise download returned {}", response.status()) }),
        );
    }

    let version = response
        .headers()
        .get("x-hammer-version")
        .and_then(|value| value.to_str().ok())
        .unwrap_or("latest")
        .to_string();
    let expected = response
        .headers()
        .get("x-hammer-sha256")
        .and_then(|value| value.to_str().ok())
        .map(|value| value.trim().to_ascii_lowercase());

    let bytes = match response.bytes().await {
        Ok(bytes) => bytes,
        Err(error) => {
            return (
                false,
                json!({ "message": format!("Enterprise download failed: {error}") }),
            )
        }
    };

    if let Some(expected) = expected.filter(|value| !value.is_empty()) {
        if sha256_hex(&bytes) != expected {
            return (
                false,
                json!({ "message": "The Enterprise package checksum does not match." }),
            );
        }
    }

    let path = std::env::temp_dir().join(format!("hammer-fleet-update-{version}.pkg"));

    if let Err(error) = std::fs::write(&path, &bytes) {
        return (
            false,
            json!({ "message": format!("The Enterprise package could not be written: {error}") }),
        );
    }

    let installer_path = path.clone();
    let result = tokio::task::spawn_blocking(move || {
        std::process::Command::new("/usr/sbin/installer")
            .args(["-pkg"])
            .arg(&installer_path)
            .args(["-target", "/"])
            .output()
    })
    .await;

    let _ = std::fs::remove_file(&path);

    match result {
        Ok(Ok(output)) if output.status.success() => (
            true,
            json!({
                "message": format!("Installed Enterprise {version}."),
                "version": version,
            }),
        ),
        Ok(Ok(output)) => {
            let stderr = String::from_utf8_lossy(&output.stderr);
            let detail = stderr.lines().last().unwrap_or("Installer failed.").trim();

            (
                false,
                json!({ "message": format!("Installer failed: {detail}") }),
            )
        }
        Ok(Err(error)) => (
            false,
            json!({ "message": format!("Installer could not start: {error}") }),
        ),
        Err(error) => (
            false,
            json!({ "message": format!("Installer task failed: {error}") }),
        ),
    }
}

fn sha256_hex(bytes: &[u8]) -> String {
    use sha2::{Digest, Sha256};

    Sha256::digest(bytes)
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn actions_are_parsed_from_the_envelope() {
        let envelope: ActionEnvelope = serde_json::from_str(
            r#"{"actions":[{"id":"act_1","kind":"hammer.update","payload":{}}]}"#,
        )
        .unwrap();

        assert_eq!(envelope.actions.len(), 1);
        assert_eq!(envelope.actions[0].id, "act_1");
        assert_eq!(envelope.actions[0].kind, "hammer.update");
    }

    #[test]
    fn an_empty_envelope_is_valid() {
        let envelope: ActionEnvelope = serde_json::from_str(r#"{"actions":[]}"#).unwrap();

        assert!(envelope.actions.is_empty());
    }

    #[test]
    fn sha256_hex_is_lowercase_hex() {
        assert_eq!(
            sha256_hex(b"abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );
    }
}
