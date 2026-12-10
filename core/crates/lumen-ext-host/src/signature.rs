use ed25519_dalek::{Signature, Signer, SigningKey, Verifier, VerifyingKey};
use sha2::{Digest, Sha256};

use crate::HostError;

pub fn sha256_hex(bytes: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(bytes);
    hex::encode(hasher.finalize())
}

pub fn sign_sha256_hex(signing_key: &SigningKey, sha256: &str) -> String {
    let normalized = sha256.trim().to_ascii_lowercase();
    let sig = signing_key.sign(normalized.as_bytes());
    hex::encode(sig.to_bytes())
}

pub fn verify_wasm_signature(
    wasm_bytes: &[u8],
    expected_sha256: &str,
    signature_hex: &str,
    public_key_hex: &str,
) -> Result<(), HostError> {
    let actual_sha = sha256_hex(wasm_bytes);
    let expected = expected_sha256.trim().to_ascii_lowercase();
    if actual_sha != expected {
        return Err(HostError::ChecksumMismatch {
            expected,
            actual: actual_sha,
        });
    }

    let pk_bytes = hex::decode(public_key_hex.trim())
        .map_err(|_| HostError::InvalidSignature("kunci publik tidak valid".to_string()))?;
    let pk_array: [u8; 32] = pk_bytes.try_into().map_err(|_| {
        HostError::InvalidSignature("panjang kunci publik bukan 32 byte".to_string())
    })?;
    let verifying_key = VerifyingKey::from_bytes(&pk_array)
        .map_err(|e| HostError::InvalidSignature(format!("kunci publik rusak: {e}")))?;

    let sig_bytes = hex::decode(signature_hex.trim())
        .map_err(|_| HostError::InvalidSignature("format tanda tangan tidak valid".to_string()))?;
    let sig_array: [u8; 64] = sig_bytes.try_into().map_err(|_| {
        HostError::InvalidSignature("panjang tanda tangan bukan 64 byte".to_string())
    })?;
    let signature = Signature::from_bytes(&sig_array);

    verifying_key
        .verify(expected.as_bytes(), &signature)
        .map_err(|_| {
            HostError::InvalidSignature("verifikasi tanda tangan ed25519 gagal".to_string())
        })
}
