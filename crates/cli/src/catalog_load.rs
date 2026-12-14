use std::path::Path;

use hammer_control_core::{manifest, Fetcher, Manifest, Result};

/// A verified catalog plus the identity metadata computed from it.
pub struct LoadedCatalog {
    pub manifest: Manifest,
    pub fetcher: Fetcher,
    pub source: String,
    pub digest: String,
    pub generated_at: Option<String>,
    /// Detached signature over the canonical manifest, when the source was signed.
    /// Only the macOS helper install path reads it.
    #[cfg_attr(not(target_os = "macos"), allow(dead_code))]
    pub signature: Option<String>,
    /// Detached ML-DSA-65 signature over the same bytes, when present.
    #[cfg_attr(not(target_os = "macos"), allow(dead_code))]
    pub ml_dsa_65: Option<String>,
}

impl LoadedCatalog {
    /// Snapshot the identity for the persistent state file.
    #[cfg(target_os = "macos")]
    pub fn state(&self, loaded_at: i64) -> hammer_control_core::CatalogState {
        hammer_control_core::CatalogState {
            source: self.source.clone(),
            digest: self.digest.clone(),
            generated_at: self.generated_at.clone(),
            schema_version: self.manifest.schema_version,
            loaded_at,
        }
    }
}

/// Load and, when signed, verify the catalog used by the CLI commands.
pub async fn load(
    source: &str,
    catalog_key: Option<&Path>,
    profile_pq_key: Option<&str>,
) -> Result<LoadedCatalog> {
    let fetcher = Fetcher::new()?;
    let embedded = manifest::embedded_public_keys()?;
    let embedded_pq = manifest::embedded_pq_public_keys()?;
    let keys = match catalog_key {
        Some(path) => {
            if !allow_override(embedded.len() + embedded_pq.len(), cfg!(debug_assertions)) {
                return Err(
                    "this build embeds a catalog key; --catalog-key is only allowed when the build has no embedded key".into(),
                );
            }
            tracing::debug!("using catalog key {}", path.display());
            vec![manifest::read_verifying_key(path)?]
        }
        None => embedded,
    };

    // An ML-DSA key delivered by the managed profile is trusted the same way
    // the embedded release key is: the profile is root-owned and managed by the
    // MDM. The control plane uses it for the per-environment catalog.
    let mut pq_keys: Vec<Vec<u8>> = Vec::new();

    let mut sources = vec![profile_pq_key.map(str::to_string)];

    // A self-serve Mac has no managed profile. The app passes the claim's key
    // in this variable. The root helper never reads it.
    sources.push(std::env::var("HAMMER_CONTROL_CATALOG_PQ_PUBKEY").ok());

    for text in sources.into_iter().flatten() {
        for key in manifest::parse_pq_public_keys(text.trim())? {
            if !pq_keys.iter().any(|existing| existing == &key) {
                pq_keys.push(key);
            }
        }
    }

    if keys.is_empty() && embedded_pq.is_empty() && pq_keys.is_empty() {
        return Err(
            "this build has no catalog public key; pass --catalog-key <public-key> or rebuild with HAMMER_CONTROL_CATALOG_PUBKEY".into(),
        );
    }

    let (manifest, signed, generated_at, signed_manifest) =
        manifest::load_catalog_keys_detail(source, &keys, &pq_keys, &fetcher).await?;
    if !signed {
        tracing::warn!("unsigned catalog directory; release builds only accept a signed manifest");
    }
    let digest = manifest.digest()?;
    let loaded = LoadedCatalog {
        manifest,
        fetcher,
        source: source.to_string(),
        digest,
        generated_at,
        signature: signed_manifest
            .as_ref()
            .and_then(|envelope| envelope.signature.clone()),
        ml_dsa_65: signed_manifest.and_then(|envelope| envelope.ml_dsa_65),
    };
    if let Err(error) = crate::snapshots::record(
        &loaded.manifest,
        &loaded.digest,
        loaded.generated_at.as_deref(),
    ) {
        tracing::warn!("could not write a catalog snapshot: {error}");
    }
    Ok(loaded)
}

/// A runtime key may override only a build with no embedded key.
///
/// Debug builds are allowed to override an embedded key for development. A
/// release binary that embeds a key (the GitHub release) is locked to it, so a
/// user cannot be redirected to another trust root. A release binary with no
/// embedded key (for example `cargo install`) can be given the published key.
pub(crate) fn allow_override(embedded_keys: usize, debug_build: bool) -> bool {
    debug_build || embedded_keys == 0
}

#[cfg(test)]
mod tests {
    use super::allow_override;

    #[test]
    fn debug_builds_may_override_an_embedded_key() {
        assert!(allow_override(1, true));
    }

    #[test]
    fn a_release_with_an_embedded_key_cannot_be_redirected() {
        assert!(!allow_override(1, false));
    }

    #[test]
    fn a_release_without_an_embedded_key_may_use_a_path() {
        assert!(allow_override(0, false));
    }
}
