//! Compiled catalog manifest and its Ed25519 signature.

use std::cmp::Ordering;
use std::collections::HashSet;
use std::path::Path;

use ed25519_dalek::{Signature, Signer, SigningKey, Verifier, VerifyingKey};
use serde::{Deserialize, Serialize};

use crate::catalog::{self, App};
use crate::version_source::Fetcher;
use crate::Result;

/// Bumped when the manifest shape changes incompatibly.
pub const SCHEMA_VERSION: u32 = 1;

/// Unsigned TOML directories are a development convenience, never a release
/// fallback. This is the single policy switch, tested in both directions.
pub const ALLOW_UNSIGNED_DIRS: bool = cfg!(debug_assertions);

/// All catalog entries in one document.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Manifest {
    pub schema_version: u32,
    pub apps: Vec<App>,
}

impl Manifest {
    /// Build a deterministic manifest, sorted by app id.
    pub fn from_apps(mut apps: Vec<App>) -> Self {
        apps.sort_by(|a, b| a.id.cmp(&b.id));
        Self {
            schema_version: SCHEMA_VERSION,
            apps,
        }
    }

    /// The canonical bytes that the signature covers.
    pub fn to_bytes(&self) -> Result<Vec<u8>> {
        Ok(serde_json::to_vec(self)?)
    }

    /// Hex encoding of the canonical bytes, safe to send over the helper socket.
    pub fn to_hex(&self) -> Result<String> {
        Ok(crate::hex::encode(&self.to_bytes()?))
    }

    /// Parse canonical bytes previously produced by [`Self::to_hex`].
    pub fn from_hex(text: &str) -> Result<Self> {
        let bytes = crate::hex::decode(text)?;
        serde_json::from_slice(&bytes).map_err(|e| format!("catalog manifest: {e}").into())
    }

    /// SHA-256 of the canonical manifest bytes, prefixed with `sha256:`.
    ///
    /// Canonicalisation comes from `to_bytes`, so whitespace or key order in
    /// the file does not change the digest.
    pub fn digest(&self) -> Result<String> {
        Ok(format!(
            "sha256:{}",
            crate::download::sha256_hex(&self.to_bytes()?)
        ))
    }

    /// The first 12 hex characters of [`Self::digest`], for display.
    pub fn short_digest(&self) -> Result<String> {
        Ok(short_digest(&self.digest()?))
    }

    pub fn to_pretty_json(&self) -> Result<String> {
        Ok(serde_json::to_string_pretty(self)?)
    }

    /// Reject a manifest written for a different schema version.
    pub fn check_schema_version(&self) -> Result<()> {
        match self.schema_version.cmp(&SCHEMA_VERSION) {
            Ordering::Equal => Ok(()),
            Ordering::Greater => Err(format!(
                "catalog schema version {} is newer than this build supports ({}); upgrade hammer-control",
                self.schema_version, SCHEMA_VERSION
            )
            .into()),
            Ordering::Less => Err(format!(
                "catalog schema version {} is no longer supported (expected {})",
                self.schema_version, SCHEMA_VERSION
            )
            .into()),
        }
    }

    /// Run the same entry checks as the directory loader.
    pub fn validate(&self) -> Result<()> {
        let mut ids = HashSet::new();
        for app in &self.apps {
            app.validate()?;
            if !ids.insert(app.id.as_str()) {
                return Err(format!("duplicate app id {:?}", app.id).into());
            }
        }
        Ok(())
    }
}

/// A manifest plus its detached Ed25519 signature, both in one JSON file.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SignedManifest {
    pub manifest: Manifest,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub signature: Option<String>,
    /// When `catalog build` produced this envelope. Informational only: the
    /// signature covers the canonical manifest bytes, never this field.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub generated_at: Option<String>,
    /// Detached ML-DSA-65 signature over the canonical manifest bytes, hex encoded.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ml_dsa_65: Option<String>,
}

/// Shorten a `sha256:<hex>` digest to `sha256:<first 12 hex>`.
pub fn short_digest(digest: &str) -> String {
    let hex = digest.strip_prefix("sha256:").unwrap_or(digest);
    format!("sha256:{}", &hex[..hex.len().min(12)])
}

impl SignedManifest {
    /// Verify the signature over the canonical manifest bytes.
    pub fn verify(&self, key: &VerifyingKey) -> Result<()> {
        let bytes = self.manifest.to_bytes()?;
        let signature = decode_signature(
            self.signature
                .as_deref()
                .ok_or("catalog has no Ed25519 signature")?,
        )?;
        key.verify(&bytes, &signature)
            .map_err(|_| "catalog signature does not match")?;
        self.manifest.check_schema_version()?;
        self.manifest.validate()
    }

    /// Verify against any of the trusted keys.
    ///
    /// A release can embed an old and a new key during rotation; the catalog
    /// only needs to be signed by one of them.
    pub fn verify_any(&self, keys: &[VerifyingKey]) -> Result<()> {
        if keys.is_empty() {
            return Err("signed catalog requires a public key".into());
        }
        let bytes = self.manifest.to_bytes()?;
        let signature = decode_signature(
            self.signature
                .as_deref()
                .ok_or("catalog has no Ed25519 signature")?,
        )?;
        if !keys
            .iter()
            .any(|key| key.verify(&bytes, &signature).is_ok())
        {
            return Err("catalog signature does not match any trusted key".into());
        }
        self.manifest.check_schema_version()?;
        self.manifest.validate()
    }

    /// Verify the ML-DSA-65 signature with any of the trusted keys.
    pub fn verify_pq_any(&self, keys: &[Vec<u8>]) -> Result<()> {
        if keys.is_empty() {
            return Err("signed catalog requires an ML-DSA public key".into());
        }

        let signature = self
            .ml_dsa_65
            .as_deref()
            .ok_or("catalog has no ML-DSA signature")?;
        let signature = crate::pq::decode_hex(signature)?;
        let bytes = self.manifest.to_bytes()?;

        if !keys
            .iter()
            .any(|key| crate::pq::verify(&bytes, &signature, key).is_ok())
        {
            return Err("catalog ML-DSA signature does not match any trusted key".into());
        }

        Ok(())
    }

    /// Verify Ed25519, and ML-DSA when a PQ key is configured or required.
    pub fn verify_dual(
        &self,
        ed25519_keys: &[VerifyingKey],
        pq_keys: &[Vec<u8>],
        require_pq: bool,
    ) -> Result<()> {
        if !pq_keys.is_empty() {
            // A PQ build accepts an ML-DSA-only catalog.
            self.verify_pq_any(pq_keys)?;

            return Ok(());
        }

        if require_pq {
            self.verify_pq_any(pq_keys)?;

            return Ok(());
        }

        self.verify_any(ed25519_keys)
    }

    pub fn to_pretty_json(&self) -> Result<String> {
        Ok(serde_json::to_string_pretty(self)?)
    }
}

/// Sign a manifest with a private key.
pub fn sign(manifest: &Manifest, key: &SigningKey) -> Result<SignedManifest> {
    sign_at(manifest, key, None)
}

/// Sign a manifest and record when the envelope was produced.
pub fn sign_at(
    manifest: &Manifest,
    key: &SigningKey,
    generated_at: Option<String>,
) -> Result<SignedManifest> {
    let bytes = manifest.to_bytes()?;
    let signature = key.sign(&bytes);
    Ok(SignedManifest {
        manifest: manifest.clone(),
        signature: Some(crate::hex::encode(&signature.to_bytes())),
        generated_at,
        ml_dsa_65: None,
    })
}

/// Sign a manifest with ML-DSA-65 only.
pub fn sign_pq(
    manifest: &Manifest,
    pq_seed: &[u8],
    generated_at: Option<String>,
) -> Result<SignedManifest> {
    let bytes = manifest.to_bytes()?;

    Ok(SignedManifest {
        manifest: manifest.clone(),
        signature: None,
        generated_at,
        ml_dsa_65: Some(crate::pq::encode_hex(&crate::pq::sign(&bytes, pq_seed)?)),
    })
}

/// Sign a manifest with Ed25519 and ML-DSA-65.
pub fn sign_at_dual(
    manifest: &Manifest,
    key: &SigningKey,
    pq_seed: &[u8],
    generated_at: Option<String>,
) -> Result<SignedManifest> {
    let bytes = manifest.to_bytes()?;
    let mut signed = sign_at(manifest, key, generated_at)?;
    signed.ml_dsa_65 = Some(crate::pq::encode_hex(&crate::pq::sign(&bytes, pq_seed)?));

    Ok(signed)
}

/// Generate a fresh Ed25519 key pair.
/// Sign arbitrary bytes, such as the update manifest, with a release key.
pub fn sign_bytes(bytes: &[u8], key: &SigningKey) -> String {
    crate::hex::encode(&key.sign(bytes).to_bytes())
}

/// Verify arbitrary bytes against a hex Ed25519 signature.
pub fn verify_bytes(bytes: &[u8], signature: &str, key: &VerifyingKey) -> Result<()> {
    let signature = decode_signature(signature)?;
    key.verify(bytes, &signature)
        .map_err(|_| "signature does not match".into())
}

pub fn generate_keypair() -> (SigningKey, VerifyingKey) {
    let mut seed = [0u8; 32];
    getrandom::fill(&mut seed).expect("operating system randomness");
    let signing = SigningKey::from_bytes(&seed);
    let verifying = signing.verifying_key();
    (signing, verifying)
}

pub fn encode_signing_key(key: &SigningKey) -> String {
    crate::hex::encode(&key.to_bytes())
}

pub fn decode_signing_key(text: &str) -> Result<SigningKey> {
    let bytes = crate::hex::decode(text)?;
    let array: [u8; 32] = bytes
        .as_slice()
        .try_into()
        .map_err(|_| "private key must be 32 bytes")?;
    Ok(SigningKey::from_bytes(&array))
}

pub fn encode_verifying_key(key: &VerifyingKey) -> String {
    crate::hex::encode(key.as_bytes())
}

pub fn decode_verifying_key(text: &str) -> Result<VerifyingKey> {
    let bytes = crate::hex::decode(text)?;
    let array: [u8; 32] = bytes
        .as_slice()
        .try_into()
        .map_err(|_| "public key must be 32 bytes")?;
    VerifyingKey::from_bytes(&array).map_err(|e| format!("invalid public key: {e}").into())
}

pub fn read_signing_key(path: &Path) -> Result<SigningKey> {
    let text = std::fs::read_to_string(path).map_err(|e| format!("{}: {e}", path.display()))?;
    decode_signing_key(text.trim()).map_err(|e| format!("{}: {e}", path.display()).into())
}

pub fn read_verifying_key(path: &Path) -> Result<VerifyingKey> {
    let text = std::fs::read_to_string(path).map_err(|e| format!("{}: {e}", path.display()))?;
    decode_verifying_key(text.trim()).map_err(|e| format!("{}: {e}", path.display()).into())
}

pub fn read_signed_manifest(path: &Path) -> Result<SignedManifest> {
    let text = std::fs::read_to_string(path).map_err(|e| format!("{}: {e}", path.display()))?;
    let signed = serde_json::from_str(&text).map_err(|e| format!("{}: {e}", path.display()))?;
    Ok(signed)
}

/// The public keys baked into this build.
///
/// Set `HAMMER_CONTROL_CATALOG_PUBKEY` to one or more hex-encoded public keys,
/// separated by commas, newlines or whitespace, when building a release.
/// `--catalog-key` in debug builds overrides this.
pub fn embedded_public_keys() -> Result<Vec<VerifyingKey>> {
    match option_env!("HAMMER_CONTROL_CATALOG_PUBKEY") {
        Some(value) => parse_public_keys(value),
        None => Ok(Vec::new()),
    }
}

/// ML-DSA public keys baked into this build, if any.
pub fn embedded_pq_public_keys() -> Result<Vec<Vec<u8>>> {
    match option_env!("HAMMER_CONTROL_PQ_PUBKEY") {
        Some(value) => parse_pq_public_keys(value),
        None => Ok(Vec::new()),
    }
}

/// ML-DSA public keys delivered by the managed profile.
///
/// The profile at `/Library/Managed Preferences` is root-owned and installed by
/// the MDM, so a key in it is trusted the same way the embedded release key is.
/// The control plane uses it to publish a per-environment catalog with approved
/// versions and rollbacks. Other platforms have no managed profile.
pub fn managed_pq_public_keys() -> Result<Vec<Vec<u8>>> {
    #[cfg(target_os = "macos")]
    {
        use std::path::PathBuf;

        const DOMAIN: &str = "com.helloworldpc.hammer-control.enterprise";

        let profile = PathBuf::from("/Library/Managed Preferences").join(format!("{DOMAIN}.plist"));
        let enrollment = std::env::var_os("HAMMER_CONTROL_CATALOG_KEY_FILE")
            .map(PathBuf::from)
            .unwrap_or_else(|| {
                PathBuf::from("/Library/Application Support/Hammer Control/catalog.pq.pub")
            });

        let mut keys = pq_keys_from_managed_profile(&profile)?;

        for key in pq_keys_from_enrollment_file(&enrollment)? {
            if !keys.iter().any(|existing| existing == &key) {
                keys.push(key);
            }
        }

        Ok(keys)
    }

    #[cfg(not(target_os = "macos"))]
    {
        Ok(Vec::new())
    }
}

/// Read the ML-DSA catalog key a self-serve Mac enrolled with.
///
/// The app writes this file with administrator approval, so it is root-owned.
#[cfg(target_os = "macos")]
fn pq_keys_from_enrollment_file(path: &Path) -> Result<Vec<Vec<u8>>> {
    if !path.exists() {
        return Ok(Vec::new());
    }

    let text = std::fs::read_to_string(path).map_err(|e| format!("{}: {e}", path.display()))?;

    parse_pq_public_keys(text.trim())
}

/// Read the ML-DSA catalog key from a managed profile plist.
#[cfg(target_os = "macos")]
fn pq_keys_from_managed_profile(path: &Path) -> Result<Vec<Vec<u8>>> {
    if !path.exists() {
        return Ok(Vec::new());
    }

    let value = plist::Value::from_file(path).map_err(|e| format!("{}: {e}", path.display()))?;
    let Some(dict) = value.as_dictionary() else {
        return Ok(Vec::new());
    };
    let Some(text) = dict
        .get("catalog_pq_public_key")
        .and_then(|value| value.as_string())
    else {
        return Ok(Vec::new());
    };

    parse_pq_public_keys(text)
}

/// Parse comma, newline or whitespace separated ML-DSA public keys.
pub fn parse_pq_public_keys(value: &str) -> Result<Vec<Vec<u8>>> {
    let mut keys = Vec::new();

    for part in value.split([',', '\n']) {
        for part in part.split_whitespace() {
            let key =
                crate::pq::decode_hex(part).map_err(|e| format!("catalog ML-DSA key: {e}"))?;

            if key.len() != crate::pq::PUBLIC_KEY_LEN {
                return Err(format!(
                    "catalog ML-DSA key must be {} bytes",
                    crate::pq::PUBLIC_KEY_LEN
                )
                .into());
            }

            keys.push(key);
        }
    }

    Ok(keys)
}

pub fn parse_public_keys(value: &str) -> Result<Vec<VerifyingKey>> {
    let mut keys = Vec::new();
    for part in value.split([',', '\n']) {
        for part in part.split_whitespace() {
            let key = decode_verifying_key(part)
                .map_err(|e| format!("HAMMER_CONTROL_CATALOG_PUBKEY: {e}"))?;
            keys.push(key);
        }
    }
    Ok(keys)
}

/// Load a catalog from a directory, a signed manifest file, or a URL.
///
/// The boolean is `true` for a verified signed manifest and `false` for an
/// unsigned development directory.
pub async fn load_catalog(
    source: &str,
    key: Option<&VerifyingKey>,
    fetcher: &Fetcher,
) -> Result<(Manifest, bool)> {
    load_catalog_with(source, key, fetcher, ALLOW_UNSIGNED_DIRS).await
}

/// Load a catalog and verify it against any of `keys`.
pub async fn load_catalog_keys(
    source: &str,
    keys: &[VerifyingKey],
    fetcher: &Fetcher,
) -> Result<(Manifest, bool)> {
    let (manifest, signed, _, _) =
        load_catalog_keys_with(source, keys, &[], fetcher, ALLOW_UNSIGNED_DIRS).await?;
    Ok((manifest, signed))
}

/// Load a catalog and also return the optional `generated_at` envelope field.
pub async fn load_catalog_keys_meta(
    source: &str,
    keys: &[VerifyingKey],
    fetcher: &Fetcher,
) -> Result<(Manifest, bool, Option<String>)> {
    let (manifest, signed, generated_at, _) =
        load_catalog_keys_with(source, keys, &[], fetcher, ALLOW_UNSIGNED_DIRS).await?;
    Ok((manifest, signed, generated_at))
}

/// Load a catalog and keep the signed envelope so a privileged helper can
/// verify the same signature before installing.
pub async fn load_catalog_keys_detail(
    source: &str,
    keys: &[VerifyingKey],
    profile_pq_keys: &[Vec<u8>],
    fetcher: &Fetcher,
) -> Result<(Manifest, bool, Option<String>, Option<SignedManifest>)> {
    load_catalog_keys_with(source, keys, profile_pq_keys, fetcher, ALLOW_UNSIGNED_DIRS).await
}

async fn load_catalog_with(
    source: &str,
    key: Option<&VerifyingKey>,
    fetcher: &Fetcher,
    allow_unsigned_dirs: bool,
) -> Result<(Manifest, bool)> {
    let keys: Vec<VerifyingKey> = key.into_iter().copied().collect();
    let (manifest, signed, _, _) =
        load_catalog_keys_with(source, &keys, &[], fetcher, allow_unsigned_dirs).await?;
    Ok((manifest, signed))
}

async fn load_catalog_keys_with(
    source: &str,
    keys: &[VerifyingKey],
    profile_pq_keys: &[Vec<u8>],
    fetcher: &Fetcher,
    allow_unsigned_dirs: bool,
) -> Result<(Manifest, bool, Option<String>, Option<SignedManifest>)> {
    if source.starts_with("http://") || source.starts_with("https://") {
        let pq_keys = merged_pq_public_keys(profile_pq_keys)?;

        if keys.is_empty() && pq_keys.is_empty() {
            return Err("signed catalog requires a public key".into());
        }

        let body = fetcher.text(source).await?;
        let signed: SignedManifest =
            serde_json::from_str(&body).map_err(|e| format!("{source}: {e}"))?;
        signed.verify_dual(keys, &pq_keys, !pq_keys.is_empty())?;
        let manifest = signed.manifest.clone();
        let generated_at = signed.generated_at.clone();
        return Ok((manifest, true, generated_at, Some(signed)));
    }

    let path = Path::new(source);
    if path.is_dir() {
        if !allow_unsigned_dirs {
            return Err(
                "release builds require a signed catalog manifest; an unsigned TOML directory is only accepted in debug builds"
                    .into(),
            );
        }
        let apps = catalog::load_dir(path)?;
        let manifest = Manifest::from_apps(apps);
        manifest.validate()?;
        return Ok((manifest, false, None, None));
    }
    if path.is_file() {
        let pq_keys = merged_pq_public_keys(profile_pq_keys)?;

        if keys.is_empty() && pq_keys.is_empty() {
            return Err("signed catalog requires a public key".into());
        }

        let signed = read_signed_manifest(path)?;
        signed.verify_dual(keys, &pq_keys, !pq_keys.is_empty())?;
        let manifest = signed.manifest.clone();
        let generated_at = signed.generated_at.clone();
        return Ok((manifest, true, generated_at, Some(signed)));
    }

    Err(format!("catalog not found: {source}").into())
}

/// Merge the baked ML-DSA keys with keys delivered by the managed profile.
fn merged_pq_public_keys(extra: &[Vec<u8>]) -> Result<Vec<Vec<u8>>> {
    let mut keys = embedded_pq_public_keys()?;

    for key in extra {
        if !keys.iter().any(|existing| existing == key) {
            keys.push(key.clone());
        }
    }

    Ok(keys)
}

/// A [`CatalogSource`](crate::traits::CatalogSource) backed by a manifest.
#[derive(Debug, Clone)]
pub struct ManifestCatalog {
    pub manifest: Manifest,
}

impl crate::traits::CatalogSource for ManifestCatalog {
    fn apps(&self) -> Result<Vec<App>> {
        Ok(self.manifest.apps.clone())
    }
}

fn decode_signature(text: &str) -> Result<Signature> {
    let bytes = crate::hex::decode(text)?;
    let array: [u8; 64] = bytes
        .as_slice()
        .try_into()
        .map_err(|_| "signature must be 64 bytes")?;
    Ok(Signature::from_bytes(&array))
}

#[cfg(test)]
mod tests {
    use std::fs;
    use std::path::PathBuf;
    use std::time::{SystemTime, UNIX_EPOCH};

    use super::*;
    use crate::catalog::{DownloadUrls, InstallerType, VersionSource};

    const VALID_TOML: &str = r#"
        id = "slack"
        name = "Slack"
        bundle_id = "com.tinyspeck.slackmacgap"
        install_path = "/Applications/Slack.app"
        installer_type = "pkg"
        expected_team_id = "BQR82RBBHL"

        [download_url]
        universal = "https://example.com/Slack-1.2.3.pkg"

        [version_source]
        type = "fixed_url"
        url = "https://example.com/Slack-1.2.3.pkg"
    "#;

    fn temp_dir(name: &str) -> PathBuf {
        let stamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        std::env::temp_dir().join(format!(
            "hammer-control-manifest-{name}-{}-{stamp}",
            std::process::id()
        ))
    }

    fn app(id: &str) -> App {
        App {
            id: id.into(),
            name: format!("App {id}"),
            bundle_id: format!("com.example.{id}"),
            install_path: format!("/Applications/App {id}.app"),
            version_source: Some(VersionSource::FixedUrl {
                url: "https://example.com/App-1.2.3.dmg".into(),
            }),
            download_url: DownloadUrls {
                universal: Some("https://example.com/App-1.2.3.dmg".into()),
                ..DownloadUrls::default()
            },
            installer_type: InstallerType::Dmg,
            install_mode: Default::default(),
            managed_by: None,
            expected_team_id: "BQR82RBBHL".into(),
            installed_version_key: Default::default(),
            version_command: None,
            sha256: None,
            blocking_processes: Vec::new(),
            min_os: None,
            ..App::default()
        }
    }

    #[test]
    fn dual_signs_and_verifies() {
        let (signing, verifying) = generate_keypair();
        let (pq_seed, pq_public) = crate::pq::generate_keypair();
        let manifest = Manifest::from_apps(vec![app("slack")]);
        let signed = sign_at_dual(&manifest, &signing, &pq_seed, None).unwrap();

        signed.verify_any(&[verifying]).unwrap();
        signed
            .verify_pq_any(std::slice::from_ref(&pq_public))
            .unwrap();
        signed
            .verify_dual(&[verifying], &[pq_public], true)
            .unwrap();

        let mut tampered = signed.clone();
        tampered.ml_dsa_65 = Some("00".repeat(crate::pq::SIGNATURE_LEN));
        assert!(tampered
            .verify_pq_any(&[vec![0; crate::pq::PUBLIC_KEY_LEN]])
            .is_err());

        let mut missing = signed;
        missing.ml_dsa_65 = None;
        assert!(missing
            .verify_pq_any(&[vec![0; crate::pq::PUBLIC_KEY_LEN]])
            .is_err());
    }

    #[test]
    fn pq_public_keys_must_be_1952_bytes() {
        assert!(parse_pq_public_keys("00").is_err());
    }

    #[test]
    fn signs_and_verifies_arbitrary_bytes() {
        let (signing, verifying) = generate_keypair();
        let bytes = b"update manifest";
        let signature = sign_bytes(bytes, &signing);

        verify_bytes(bytes, &signature, &verifying).unwrap();
        assert!(verify_bytes(b"other", &signature, &verifying).is_err());
    }

    #[test]
    fn signs_and_verifies() {
        let manifest = Manifest::from_apps(vec![app("slack")]);
        let (signing, verifying) = generate_keypair();
        let signed = sign(&manifest, &signing).unwrap();
        signed.verify(&verifying).unwrap();
        assert_eq!(signed.signature.as_ref().unwrap().len(), 128);
    }

    #[test]
    fn accepts_either_trusted_key_during_rotation() {
        let manifest = Manifest::from_apps(vec![app("slack")]);
        let (signing, verifying_a) = generate_keypair();
        let (_signing_b, verifying_b) = generate_keypair();
        let signed = sign(&manifest, &signing).unwrap();

        signed.verify_any(&[verifying_a, verifying_b]).unwrap();
        assert!(signed.verify_any(&[verifying_b]).is_err());
        assert!(signed.verify_any(&[]).is_err());
    }

    #[test]
    fn parses_key_lists_with_commas_newlines_and_whitespace() {
        let (_signing_a, verifying_a) = generate_keypair();
        let (_signing_b, verifying_b) = generate_keypair();
        let a = encode_verifying_key(&verifying_a);
        let b = encode_verifying_key(&verifying_b);

        assert_eq!(parse_public_keys(&format!("{a},{b}")).unwrap().len(), 2);
        assert_eq!(parse_public_keys(&format!("{a}\n{b}")).unwrap().len(), 2);
        assert_eq!(parse_public_keys(&format!("{a} {b}")).unwrap().len(), 2);
        assert_eq!(parse_public_keys(&format!(" {a} , {b} ")).unwrap().len(), 2);
        assert!(parse_public_keys("").unwrap().is_empty());
        assert!(parse_public_keys("not-hex").is_err());
    }

    #[test]
    fn refuses_a_tampered_manifest() {
        let manifest = Manifest::from_apps(vec![app("slack")]);
        let (signing, verifying) = generate_keypair();
        let mut signed = sign(&manifest, &signing).unwrap();
        signed.manifest.apps[0].name = "Not Slack".into();
        assert!(signed.verify(&verifying).is_err());
    }

    #[test]
    fn refuses_the_wrong_key() {
        let manifest = Manifest::from_apps(vec![app("slack")]);
        let (signing, _) = generate_keypair();
        let (_, other_verifying) = generate_keypair();
        let signed = sign(&manifest, &signing).unwrap();
        assert!(signed.verify(&other_verifying).is_err());
    }

    #[test]
    fn key_encoding_round_trips() {
        let (signing, verifying) = generate_keypair();
        let signing_text = encode_signing_key(&signing);
        let verifying_text = encode_verifying_key(&verifying);
        assert_eq!(decode_signing_key(&signing_text).unwrap(), signing);
        assert_eq!(decode_verifying_key(&verifying_text).unwrap(), verifying);
    }

    #[test]
    fn hex_round_trips() {
        let bytes = [0x00, 0x0f, 0xa0, 0xff];
        let text = crate::hex::encode(&bytes);
        assert_eq!(text, "000fa0ff");
        assert_eq!(crate::hex::decode(&text).unwrap(), bytes);
        assert!(crate::hex::decode("0").is_err());
        assert!(crate::hex::decode("zz").is_err());
    }

    #[test]
    fn manifest_is_sorted_by_id() {
        let manifest = Manifest::from_apps(vec![app("zeta"), app("alpha")]);
        assert_eq!(
            manifest
                .apps
                .iter()
                .map(|app| app.id.as_str())
                .collect::<Vec<_>>(),
            ["alpha", "zeta"]
        );
    }

    #[test]
    fn canonical_bytes_are_stable() {
        let manifest = Manifest::from_apps(vec![app("slack")]);
        assert_eq!(manifest.to_bytes().unwrap(), manifest.to_bytes().unwrap());
    }

    #[test]
    fn digest_ignores_formatting_and_tracks_content() {
        let manifest = Manifest::from_apps(vec![app("slack")]);
        let reformatted =
            serde_json::from_str::<Manifest>(&manifest.to_pretty_json().unwrap()).unwrap();
        assert_eq!(manifest.digest().unwrap(), reformatted.digest().unwrap());

        let mut changed = manifest.clone();
        changed.apps[0].name = "Not Slack".into();
        assert_ne!(manifest.digest().unwrap(), changed.digest().unwrap());
        assert!(manifest.short_digest().unwrap().starts_with("sha256:"));
        assert_eq!(manifest.short_digest().unwrap().len(), "sha256:".len() + 12);
    }

    #[test]
    fn generated_at_is_outside_the_signature() {
        let manifest = Manifest::from_apps(vec![app("slack")]);
        let (signing, verifying) = generate_keypair();
        let signed = sign_at(&manifest, &signing, Some("2026-12-11T12:00:00Z".into())).unwrap();
        assert_eq!(signed.generated_at.as_deref(), Some("2026-12-11T12:00:00Z"));
        signed.verify(&verifying).unwrap();

        let mut tampered = signed.clone();
        tampered.generated_at = Some("2030-01-01T00:00:00Z".into());
        tampered.verify(&verifying).unwrap();
    }

    #[test]
    fn old_envelopes_without_generated_at_still_load() {
        let manifest = Manifest::from_apps(vec![app("slack")]);
        let (signing, verifying) = generate_keypair();
        let signed = sign(&manifest, &signing).unwrap();
        let mut value = serde_json::to_value(&signed).unwrap();
        value.as_object_mut().unwrap().remove("generated_at");
        let loaded: SignedManifest = serde_json::from_value(value).unwrap();
        assert_eq!(loaded.generated_at, None);
        loaded.verify(&verifying).unwrap();
    }

    #[test]
    fn a_manifest_without_a_signature_is_not_a_signed_manifest() {
        let manifest = Manifest::from_apps(vec![app("slack")]);
        let json = manifest.to_pretty_json().unwrap();
        assert!(serde_json::from_str::<SignedManifest>(&json).is_err());
    }

    #[test]
    fn refuses_a_newer_schema_version() {
        let (signing, verifying) = generate_keypair();
        let mut manifest = Manifest::from_apps(vec![app("slack")]);
        manifest.schema_version = SCHEMA_VERSION + 1;
        let signed = sign(&manifest, &signing).unwrap();
        let error = signed.verify(&verifying).unwrap_err().to_string();
        assert!(error.contains("newer"));
    }

    #[test]
    fn refuses_an_older_schema_version() {
        let (signing, verifying) = generate_keypair();
        let mut manifest = Manifest::from_apps(vec![app("slack")]);
        manifest.schema_version = 0;
        let signed = sign(&manifest, &signing).unwrap();
        let error = signed.verify(&verifying).unwrap_err().to_string();
        assert!(error.contains("no longer supported"));
    }

    #[test]
    fn refuses_invalid_apps_in_a_signed_manifest() {
        let (signing, verifying) = generate_keypair();
        let mut invalid = app("slack");
        invalid.install_path = "relative".into();
        let signed = sign(&Manifest::from_apps(vec![invalid]), &signing).unwrap();
        assert!(signed.verify(&verifying).is_err());
    }

    #[test]
    fn refuses_duplicate_ids_in_a_signed_manifest() {
        let (signing, verifying) = generate_keypair();
        let signed = sign(
            &Manifest::from_apps(vec![app("slack"), app("slack")]),
            &signing,
        )
        .unwrap();
        let error = signed.verify(&verifying).unwrap_err().to_string();
        assert!(error.contains("duplicate"));
    }

    #[test]
    fn pinned_manifest_vector() {
        let manifest = Manifest::from_apps(vec![app("slack")]);
        let json = String::from_utf8(manifest.to_bytes().unwrap()).unwrap();
        assert_eq!(
            json,
            r#"{"schema_version":1,"apps":[{"id":"slack","name":"App slack","bundle_id":"com.example.slack","install_path":"/Applications/App slack.app","version_source":{"type":"fixed_url","url":"https://example.com/App-1.2.3.dmg"},"download_url":{"universal":"https://example.com/App-1.2.3.dmg"},"installer_type":"dmg","expected_team_id":"BQR82RBBHL","blocking_processes":[]}]}"#
        );
        let signing = SigningKey::from_bytes(&[7u8; 32]);
        let verifying = signing.verifying_key();
        let signed = sign(&manifest, &signing).unwrap();
        assert_eq!(
            signed.signature.as_deref(),
            Some("0714f7a8c9540db5e5940e555b5822de05c5d9d374238386fc0a29af475079301c9afb230e728ffcbe2c79e81c8e7be8a05d892e5050c5d86b67f851809e7407")
        );
        signed.verify(&verifying).unwrap();
    }

    #[tokio::test]
    async fn load_catalog_accepts_a_directory_only_when_allowed() {
        let dir = temp_dir("dir");
        fs::create_dir_all(&dir).unwrap();
        fs::write(dir.join("slack.toml"), VALID_TOML).unwrap();
        let fetcher = Fetcher::new().unwrap();
        let source = dir.to_str().unwrap();

        let (manifest, signed) = load_catalog_with(source, None, &fetcher, true)
            .await
            .unwrap();
        assert!(!signed);
        assert_eq!(manifest.apps.len(), 1);

        let error = load_catalog_with(source, None, &fetcher, false)
            .await
            .unwrap_err()
            .to_string();
        assert!(error.contains("signed catalog"));

        fs::remove_dir_all(dir).unwrap();
    }

    #[tokio::test]
    async fn load_catalog_accepts_a_signed_manifest() {
        let dir = temp_dir("signed");
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join("catalog.json");
        let (signing, verifying) = generate_keypair();
        let signed = sign(&Manifest::from_apps(vec![app("slack")]), &signing).unwrap();
        fs::write(&path, signed.to_pretty_json().unwrap()).unwrap();
        let fetcher = Fetcher::new().unwrap();

        let (manifest, is_signed) =
            load_catalog_with(path.to_str().unwrap(), Some(&verifying), &fetcher, false)
                .await
                .unwrap();
        assert!(is_signed);
        assert_eq!(manifest.apps.len(), 1);

        fs::remove_dir_all(dir).unwrap();
    }

    #[tokio::test]
    async fn load_catalog_rejects_a_tampered_manifest() {
        let dir = temp_dir("tampered");
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join("catalog.json");
        let (signing, verifying) = generate_keypair();
        let mut signed = sign(&Manifest::from_apps(vec![app("slack")]), &signing).unwrap();
        signed.manifest.apps[0].name = "Tampered".into();
        fs::write(&path, signed.to_pretty_json().unwrap()).unwrap();
        let fetcher = Fetcher::new().unwrap();

        let error = load_catalog_with(path.to_str().unwrap(), Some(&verifying), &fetcher, false)
            .await
            .unwrap_err()
            .to_string();
        assert!(error.contains("signature"));

        fs::remove_dir_all(dir).unwrap();
    }

    #[tokio::test]
    async fn load_catalog_rejects_the_wrong_key() {
        let dir = temp_dir("wrong-key");
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join("catalog.json");
        let (signing, _) = generate_keypair();
        let (_, other_verifying) = generate_keypair();
        let signed = sign(&Manifest::from_apps(vec![app("slack")]), &signing).unwrap();
        fs::write(&path, signed.to_pretty_json().unwrap()).unwrap();
        let fetcher = Fetcher::new().unwrap();

        let error = load_catalog_with(
            path.to_str().unwrap(),
            Some(&other_verifying),
            &fetcher,
            false,
        )
        .await
        .unwrap_err()
        .to_string();
        assert!(error.contains("signature"));

        fs::remove_dir_all(dir).unwrap();
    }

    #[tokio::test]
    async fn load_catalog_rejects_a_missing_key() {
        let dir = temp_dir("missing-key");
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join("catalog.json");
        let (signing, _) = generate_keypair();
        let signed = sign(&Manifest::from_apps(vec![app("slack")]), &signing).unwrap();
        fs::write(&path, signed.to_pretty_json().unwrap()).unwrap();
        let fetcher = Fetcher::new().unwrap();

        let error = load_catalog_with(path.to_str().unwrap(), None, &fetcher, false)
            .await
            .unwrap_err()
            .to_string();
        assert!(error.contains("requires a public key"));

        fs::remove_dir_all(dir).unwrap();
    }

    #[tokio::test]
    async fn a_profile_pq_key_verifies_a_per_environment_catalog() {
        let dir = temp_dir("profile-pq-key");
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join("catalog.json");
        let manifest = Manifest::from_apps(vec![app("slack")]);
        let (seed, public) = crate::pq::generate_keypair();
        let signature = crate::pq::sign(&manifest.to_bytes().unwrap(), &seed).unwrap();
        let signed = SignedManifest {
            manifest,
            signature: None,
            generated_at: None,
            ml_dsa_65: Some(crate::pq::encode_hex(&signature)),
        };
        fs::write(&path, signed.to_pretty_json().unwrap()).unwrap();
        let fetcher = Fetcher::new().unwrap();

        let (loaded, verified, _, _) =
            load_catalog_keys_detail(path.to_str().unwrap(), &[], &[public], &fetcher)
                .await
                .unwrap();
        assert!(verified);
        assert_eq!(loaded.apps.len(), 1);

        let (_, other_public) = crate::pq::generate_keypair();
        let error =
            load_catalog_keys_detail(path.to_str().unwrap(), &[], &[other_public], &fetcher)
                .await
                .unwrap_err()
                .to_string();
        assert!(error.contains("does not match"));

        fs::remove_dir_all(dir).unwrap();
    }

    #[cfg(target_os = "macos")]
    #[test]
    fn a_managed_profile_carries_the_environment_pq_key() {
        let dir = temp_dir("managed-profile");
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join("profile.plist");
        let (_, public) = crate::pq::generate_keypair();
        let mut dict = plist::Dictionary::new();
        dict.insert(
            "catalog_pq_public_key".into(),
            plist::Value::from(crate::pq::encode_hex(&public)),
        );
        plist::Value::Dictionary(dict).to_file_xml(&path).unwrap();

        assert_eq!(
            pq_keys_from_managed_profile(&path).unwrap(),
            vec![public.clone()]
        );

        let missing = dir.join("missing.plist");
        assert!(pq_keys_from_managed_profile(&missing).unwrap().is_empty());

        let enrollment = dir.join("catalog.pq.pub");
        fs::write(&enrollment, crate::pq::encode_hex(&public)).unwrap();
        assert_eq!(
            pq_keys_from_enrollment_file(&enrollment).unwrap(),
            vec![public]
        );

        fs::remove_dir_all(dir).unwrap();
    }
}
