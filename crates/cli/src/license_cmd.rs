//! Verify an enterprise license signature offline.

use base64::Engine as _;
use hammer_control_core::{pq, Result};

/// Verify a base64 ML-DSA-65 signature over the exact license payload string.
pub fn verify(payload: &str, signature_base64: &str, key_hex: &str) -> Result<()> {
    let key =
        pq::decode_hex(key_hex.trim()).map_err(|error| format!("license public key: {error}"))?;

    if key.len() != pq::PUBLIC_KEY_LEN {
        return Err(format!("license public key must be {} bytes", pq::PUBLIC_KEY_LEN).into());
    }

    let signature = base64::engine::general_purpose::STANDARD
        .decode(signature_base64.trim())
        .map_err(|error| format!("license signature: {error}"))?;

    if signature.len() != pq::SIGNATURE_LEN {
        return Err(format!("license signature must be {} bytes", pq::SIGNATURE_LEN).into());
    }

    pq::verify(payload.as_bytes(), &signature, &key)?;

    println!("signature ok");
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::verify;
    use hammer_control_core::pq;

    fn license() -> (String, String, String) {
        let (seed, public) = pq::generate_keypair();
        let payload =
            "v1|Acme|enterprise|control_plane,evidence|2026-01-01T00:00:00Z|2099-01-01T00:00:00Z";
        let signature = pq::sign(payload.as_bytes(), &seed).unwrap();

        (
            payload.to_string(),
            base64_signature(&signature),
            pq::encode_hex(&public),
        )
    }

    fn base64_signature(bytes: &[u8]) -> String {
        use base64::Engine as _;
        base64::engine::general_purpose::STANDARD.encode(bytes)
    }

    #[test]
    fn verifies_a_signed_license() {
        let (payload, signature, key) = license();

        assert!(verify(&payload, &signature, &key).is_ok());
    }

    #[test]
    fn rejects_a_tampered_payload() {
        let (payload, signature, key) = license();

        assert!(verify(&format!("{payload}X"), &signature, &key).is_err());
    }

    #[test]
    fn rejects_a_malformed_key() {
        let (payload, signature, _) = license();

        assert!(verify(&payload, &signature, "00").is_err());
    }
}
