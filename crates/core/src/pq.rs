//! Post-quantum signatures for release artifacts.
//!
//! The artifacts we sign today (catalog, update manifest, license, evidence)
//! use Ed25519. This crate adds ML-DSA-65 (FIPS 204) so the same bytes can be
//! signed with a post-quantum algorithm during the migration.
//!
//! Keys and signatures are raw bytes. The caller decides how to encode and
//! publish them.

use ml_dsa::Generate;
use ml_dsa::{
    EncodedSignature, EncodedVerifyingKey, KeyExport, Keypair, MlDsa65, Seed, Signature, Signer,
    SigningKey, Verifier, VerifyingKey,
};

pub const ALGORITHM: &str = "ml-dsa-65";
pub const SEED_LEN: usize = 32;
pub const PUBLIC_KEY_LEN: usize = 1952;
pub const SIGNATURE_LEN: usize = 3309;

/// Generate a new ML-DSA-65 key pair as raw seed and public key bytes.
pub fn generate_keypair() -> (Vec<u8>, Vec<u8>) {
    let signing = SigningKey::<MlDsa65>::generate();
    (
        signing.to_bytes().to_vec(),
        signing.verifying_key().to_bytes().to_vec(),
    )
}

/// Generate one Ed25519 and one ML-DSA-65 PKCS#8 DER private key for
/// `pq-doctor attest --sign-key` and `--sign-pq-key`.
pub fn generate_attestation_keys() -> Result<(Vec<u8>, Vec<u8>), String> {
    let mut seed = [0u8; 32];
    getrandom::fill(&mut seed).map_err(|error| format!("operating system randomness: {error}"))?;
    let ed_signing = ed25519_dalek::SigningKey::from_bytes(&seed);
    use ed25519_dalek::pkcs8::EncodePrivateKey as _;
    let ed_der = ed_signing
        .to_pkcs8_der()
        .map_err(|error| format!("Ed25519 PKCS#8 key: {error}"))?;

    let pq_signing = SigningKey::<MlDsa65>::generate();
    let pq_der = pq_signing
        .to_pkcs8_der()
        .map_err(|error| format!("ML-DSA-65 PKCS#8 key: {error}"))?;

    Ok((ed_der.as_bytes().to_vec(), pq_der.as_bytes().to_vec()))
}

/// Sign bytes with a raw 32-byte seed.
pub fn sign(bytes: &[u8], seed: &[u8]) -> Result<Vec<u8>, String> {
    let seed: Seed = seed.try_into().map_err(|_| "seed must be 32 bytes")?;
    let signing = SigningKey::<MlDsa65>::from_seed(&seed);

    Ok(signing.sign(bytes).encode().to_vec())
}

/// Verify a signature over bytes with a raw public key.
pub fn verify(bytes: &[u8], signature: &[u8], public_key: &[u8]) -> Result<(), String> {
    let public_key: EncodedVerifyingKey<MlDsa65> = public_key
        .try_into()
        .map_err(|_| "public key must be 1952 bytes")?;
    let verifying = VerifyingKey::<MlDsa65>::decode(&public_key);

    let signature: EncodedSignature<MlDsa65> = signature
        .try_into()
        .map_err(|_| "signature must be 3309 bytes")?;
    let signature =
        Signature::<MlDsa65>::decode(&signature).ok_or("signature encoding is invalid")?;

    verifying
        .verify(bytes, &signature)
        .map_err(|_| "signature does not match".to_string())
}

/// Hex encoding used by the release tooling and the docs.
pub fn encode_hex(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut out = String::with_capacity(bytes.len() * 2);

    for byte in bytes {
        out.push(HEX[(byte >> 4) as usize] as char);
        out.push(HEX[(byte & 0x0f) as usize] as char);
    }

    out
}

/// Decode a hex string produced by [`encode_hex`].
pub fn decode_hex(text: &str) -> Result<Vec<u8>, String> {
    let text = text.trim();

    if !text.len().is_multiple_of(2) {
        return Err("hex string has an odd length".into());
    }

    let mut bytes = Vec::with_capacity(text.len() / 2);

    for pair in text.as_bytes().chunks(2) {
        let value = std::str::from_utf8(pair).map_err(|_| "hex string is not UTF-8")?;
        bytes.push(u8::from_str_radix(value, 16).map_err(|_| "hex string is invalid")?);
    }

    Ok(bytes)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn signs_and_verifies() {
        let (seed, public) = generate_keypair();
        assert_eq!(seed.len(), SEED_LEN);
        assert_eq!(public.len(), PUBLIC_KEY_LEN);

        let signature = sign(b"release", &seed).unwrap();
        assert_eq!(signature.len(), SIGNATURE_LEN);

        verify(b"release", &signature, &public).unwrap();
        assert!(verify(b"other", &signature, &public).is_err());
    }

    #[test]
    fn generates_pkcs8_attestation_keys() {
        let (ed, pq) = generate_attestation_keys().unwrap();

        assert!(ed.len() > 16);
        assert!(pq.len() > 16);
        assert_ne!(ed, pq);
    }

    #[test]
    fn rejects_bad_lengths() {
        assert!(sign(b"release", &[0; 31]).is_err());
        assert!(verify(b"release", &[0; 10], &[0; 10]).is_err());
    }
}
