//! Resolve the per-device ring and catalog from the control plane.
//!
//! The managed profile carries one catalog URL. A ring-aware control plane can
//! return a catalog pinned to the approved versions for this Mac's ring.

#[cfg(target_os = "macos")]
pub async fn catalog_url(base: Option<&str>, token: Option<&str>) -> Option<String> {
    use std::time::Duration;

    let base = base?.trim().trim_end_matches('/');
    let token = token?.trim();

    if base.is_empty() || token.is_empty() {
        return None;
    }

    let identity = hammer_control_macos::machine_identity().ok()?;
    let serial = identity.serial?;

    let response = reqwest::Client::new()
        .get(format!("{base}/v1/device/resolve"))
        .query(&[("serial", serial.as_str())])
        .bearer_auth(token)
        .timeout(Duration::from_secs(10))
        .send()
        .await
        .ok()?;

    if !response.status().is_success() {
        return None;
    }

    let value: serde_json::Value = response.json().await.ok()?;

    value
        .get("catalog_url")
        .and_then(|value| value.as_str())
        .filter(|value| !value.is_empty())
        .map(ToString::to_string)
}

#[cfg(not(target_os = "macos"))]
pub async fn catalog_url(_base: Option<&str>, _token: Option<&str>) -> Option<String> {
    None
}
