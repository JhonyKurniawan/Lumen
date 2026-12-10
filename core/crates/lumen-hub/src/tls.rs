use std::fs;
use std::io::Cursor;
use std::path::Path;
use std::sync::{Arc, Once};

use rcgen::{CertificateParams, DnType, KeyPair, SanType};
use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::pki_types::{CertificateDer, PrivateKeyDer, ServerName, UnixTime};
use rustls::{
    ClientConfig, DigitallySignedStruct, Error as TlsError, ServerConfig, SignatureScheme,
};
use sha2::{Digest, Sha256};

use crate::types::HubError;

static CRYPTO_INIT: Once = Once::new();

#[allow(deprecated)]
fn ring_provider() -> rustls::crypto::CryptoProvider {
    rustls::crypto::ring::default_provider()
}

pub fn ensure_crypto_provider() {
    CRYPTO_INIT.call_once(|| {
        let _ = ring_provider().install_default();
    });
}

pub struct HubCertificate {
    pub cert_chain: Vec<CertificateDer<'static>>,
    pub key: PrivateKeyDer<'static>,
    pub sha256_hex: String,
}

/// Loads an existing self-signed TLS certificate from `hub_dir`, or generates and persists a new one.
pub fn load_or_create_cert(
    hub_dir: &Path,
    san_hosts: &[String],
) -> Result<HubCertificate, HubError> {
    ensure_crypto_provider();
    fs::create_dir_all(hub_dir)?;
    let cert_path = hub_dir.join("hub_cert.pem");
    let key_path = hub_dir.join("hub_key.pem");

    let (cert_pem, key_pem) = if cert_path.exists() && key_path.exists() {
        (
            fs::read_to_string(&cert_path)?,
            fs::read_to_string(&key_path)?,
        )
    } else {
        let mut params = CertificateParams::new(vec!["localhost".to_string()])
            .map_err(|e| HubError::Tls(e.to_string()))?;
        params
            .distinguished_name
            .push(DnType::CommonName, "Lumen PC Hub");
        params
            .subject_alt_names
            .push(SanType::IpAddress(std::net::IpAddr::V4(
                std::net::Ipv4Addr::LOCALHOST,
            )));
        for h in san_hosts {
            if let Ok(ip) = h.parse::<std::net::IpAddr>() {
                params.subject_alt_names.push(SanType::IpAddress(ip));
            } else if let Ok(dns) = h.clone().try_into() {
                params.subject_alt_names.push(SanType::DnsName(dns));
            }
        }
        let key_pair = KeyPair::generate().map_err(|e| HubError::Tls(e.to_string()))?;
        let cert = params
            .self_signed(&key_pair)
            .map_err(|e| HubError::Tls(e.to_string()))?;
        let c_pem = cert.pem();
        let k_pem = key_pair.serialize_pem();
        fs::write(&cert_path, &c_pem)?;
        fs::write(&key_path, &k_pem)?;
        (c_pem, k_pem)
    };

    let mut cert_reader = Cursor::new(cert_pem.as_bytes());
    let certs: Vec<CertificateDer<'static>> = rustls_pemfile::certs(&mut cert_reader)
        .collect::<Result<Vec<_>, _>>()
        .map_err(|e| HubError::Tls(e.to_string()))?;
    let leaf = certs
        .first()
        .ok_or_else(|| HubError::Tls("sertifikat hub kosong".to_string()))?;
    let sha256_hex = sha256_of_bytes(leaf.as_ref());

    let mut key_reader = Cursor::new(key_pem.as_bytes());
    let key = rustls_pemfile::private_key(&mut key_reader)
        .map_err(|e| HubError::Tls(e.to_string()))?
        .ok_or_else(|| HubError::Tls("kunci privat hub tidak ditemukan".to_string()))?;

    Ok(HubCertificate {
        cert_chain: certs,
        key,
        sha256_hex,
    })
}

pub fn build_server_config(cert: HubCertificate) -> Result<Arc<ServerConfig>, HubError> {
    ensure_crypto_provider();
    let cfg = ServerConfig::builder()
        .with_no_client_auth()
        .with_single_cert(cert.cert_chain, cert.key)
        .map_err(|e| HubError::Tls(e.to_string()))?;
    Ok(Arc::new(cfg))
}

/// Builds a rustls ClientConfig that pins strictly to the exact leaf certificate SHA-256 fingerprint.
pub fn build_pinned_client_config(expected_sha256_hex: &str) -> Result<ClientConfig, HubError> {
    ensure_crypto_provider();
    let expected = hex::decode(expected_sha256_hex.trim())
        .map_err(|_| HubError::Tls("pin sha256 sertifikat bukan hex valid".to_string()))?;
    if expected.len() != 32 {
        return Err(HubError::Tls(
            "pin sha256 sertifikat harus 32 byte (64 karakter hex)".to_string(),
        ));
    }
    let verifier = Arc::new(PinnedCertVerifier {
        expected_sha256: expected,
    });
    Ok(ClientConfig::builder()
        .dangerous()
        .with_custom_certificate_verifier(verifier)
        .with_no_client_auth())
}

pub fn sha256_of_bytes(bytes: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(bytes);
    hex::encode(hasher.finalize())
}

#[derive(Debug)]
struct PinnedCertVerifier {
    expected_sha256: Vec<u8>,
}

impl ServerCertVerifier for PinnedCertVerifier {
    fn verify_server_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp_response: &[u8],
        _now: UnixTime,
    ) -> Result<ServerCertVerified, TlsError> {
        let mut hasher = Sha256::new();
        hasher.update(end_entity.as_ref());
        let actual = hasher.finalize();
        if actual.as_slice() == self.expected_sha256.as_slice() {
            Ok(ServerCertVerified::assertion())
        } else {
            Err(TlsError::InvalidCertificate(
                rustls::CertificateError::BadSignature,
            ))
        }
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, TlsError> {
        rustls::crypto::verify_tls12_signature(
            message,
            cert,
            dss,
            &ring_provider().signature_verification_algorithms,
        )
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, TlsError> {
        rustls::crypto::verify_tls13_signature(
            message,
            cert,
            dss,
            &ring_provider().signature_verification_algorithms,
        )
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        ring_provider()
            .signature_verification_algorithms
            .supported_schemes()
    }
}
