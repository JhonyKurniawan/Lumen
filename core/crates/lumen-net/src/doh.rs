use std::collections::HashMap;
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr};
use std::sync::{Arc, Mutex, RwLock};
use std::time::{Duration, Instant};

use reqwest::dns::{Addrs, Name, Resolve, Resolving};
use reqwest::Certificate;

const DNS_TYPE_A: u16 = 1;
const DNS_TYPE_AAAA: u16 = 28;
const DNS_CLASS_IN: u16 = 1;
const MIN_TTL_SECS: u64 = 30;
const MAX_TTL_SECS: u64 = 3600;

/// Unfiltered DNS-over-HTTPS presets (all non-family / no adult-content filtering) plus OS default.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub enum DnsConfig {
    #[default]
    System,
    /// Cloudflare 1.1.1.1 (unfiltered, fast).
    Cloudflare,
    /// Google Public DNS 8.8.8.8 (unfiltered).
    Google,
    /// Quad9 Unsecured 9.9.9.10 (explicitly unfiltered / no blocklist).
    Quad9Unsecured,
    /// AdGuard Non-Filtering 94.140.14.140 (no adult, ad, or family filtering).
    AdGuardUnfiltered,
    /// DNS.SB 185.222.222.222 (unfiltered, no-log privacy resolver).
    DnsSb,
    /// User-supplied RFC 8484 DoH endpoint (`https://...`).
    Custom(String),
}

#[derive(Debug, Clone)]
pub struct DohEndpoint {
    pub cache_key: String,
    pub url: String,
    pub bootstrap_host: Option<&'static str>,
    pub bootstrap_ips: &'static [IpAddr],
}

const CLOUDFLARE_IPS: [IpAddr; 4] = [
    // Official cloudflare-dns.com edge IPs first (resilient when ISPs throttle/drop 1.1.1.1),
    // followed by 1.1.1.1 / 1.0.0.1 fallback.
    IpAddr::V4(Ipv4Addr::new(104, 16, 248, 249)),
    IpAddr::V4(Ipv4Addr::new(104, 16, 249, 249)),
    IpAddr::V4(Ipv4Addr::new(1, 1, 1, 1)),
    IpAddr::V4(Ipv4Addr::new(1, 0, 0, 1)),
];
const GOOGLE_IPS: [IpAddr; 2] = [
    IpAddr::V4(Ipv4Addr::new(8, 8, 8, 8)),
    IpAddr::V4(Ipv4Addr::new(8, 8, 4, 4)),
];
const QUAD9_IPS: [IpAddr; 2] = [
    IpAddr::V4(Ipv4Addr::new(9, 9, 9, 10)),
    IpAddr::V4(Ipv4Addr::new(149, 112, 112, 10)),
];
const ADGUARD_UNFILTERED_IPS: [IpAddr; 2] = [
    IpAddr::V4(Ipv4Addr::new(94, 140, 14, 140)),
    IpAddr::V4(Ipv4Addr::new(94, 140, 14, 141)),
];
const DNSSB_IPS: [IpAddr; 2] = [
    IpAddr::V4(Ipv4Addr::new(185, 222, 222, 222)),
    IpAddr::V4(Ipv4Addr::new(45, 11, 45, 11)),
];

impl DnsConfig {
    pub fn from_setting(provider: &str, custom_url: Option<&str>) -> Self {
        match provider.trim().to_ascii_lowercase().as_str() {
            "cloudflare" => Self::Cloudflare,
            "google" => Self::Google,
            "quad9" => Self::Quad9Unsecured,
            "adguard" => Self::AdGuardUnfiltered,
            "dnssb" => Self::DnsSb,
            "custom" => {
                let trimmed = custom_url.unwrap_or("").trim();
                if trimmed.starts_with("https://") || trimmed.starts_with("http://127.0.0.1") {
                    Self::Custom(trimmed.to_string())
                } else {
                    Self::System
                }
            }
            _ => Self::System,
        }
    }

    pub fn is_system(&self) -> bool {
        matches!(self, Self::System)
    }

    pub fn endpoint(&self) -> Option<DohEndpoint> {
        match self {
            Self::System => None,
            Self::Cloudflare => Some(DohEndpoint {
                cache_key: "cloudflare".to_string(),
                url: "https://cloudflare-dns.com/dns-query".to_string(),
                bootstrap_host: Some("cloudflare-dns.com"),
                bootstrap_ips: &CLOUDFLARE_IPS,
            }),
            Self::Google => Some(DohEndpoint {
                cache_key: "google".to_string(),
                url: "https://dns.google/dns-query".to_string(),
                bootstrap_host: Some("dns.google"),
                bootstrap_ips: &GOOGLE_IPS,
            }),
            Self::Quad9Unsecured => Some(DohEndpoint {
                cache_key: "quad9".to_string(),
                url: "https://dns10.quad9.net/dns-query".to_string(),
                bootstrap_host: Some("dns10.quad9.net"),
                bootstrap_ips: &QUAD9_IPS,
            }),
            Self::AdGuardUnfiltered => Some(DohEndpoint {
                cache_key: "adguard".to_string(),
                url: "https://unfiltered.adguard-dns.com/dns-query".to_string(),
                bootstrap_host: Some("unfiltered.adguard-dns.com"),
                bootstrap_ips: &ADGUARD_UNFILTERED_IPS,
            }),
            Self::DnsSb => Some(DohEndpoint {
                cache_key: "dnssb".to_string(),
                url: "https://doh.dns.sb/dns-query".to_string(),
                bootstrap_host: Some("doh.dns.sb"),
                bootstrap_ips: &DNSSB_IPS,
            }),
            Self::Custom(url) => Some(DohEndpoint {
                cache_key: format!("custom:{url}"),
                url: url.clone(),
                bootstrap_host: None,
                bootstrap_ips: &[],
            }),
        }
    }
}

#[derive(Clone)]
struct CacheEntry {
    ips: Vec<IpAddr>,
    expires_at: Instant,
}

#[derive(Clone)]
pub struct DynamicDohResolver {
    config: Arc<RwLock<DnsConfig>>,
    cache: Arc<Mutex<HashMap<(String, String), CacheEntry>>>,
    preferred_bootstrap: Arc<Mutex<HashMap<String, IpAddr>>>,
    extra_cert_pem: Option<Arc<Vec<u8>>>,
}

impl DynamicDohResolver {
    pub fn new(config: DnsConfig, extra_cert_pem: Option<Vec<u8>>) -> Self {
        Self {
            config: Arc::new(RwLock::new(config)),
            cache: Arc::new(Mutex::new(HashMap::new())),
            preferred_bootstrap: Arc::new(Mutex::new(HashMap::new())),
            extra_cert_pem: extra_cert_pem.map(Arc::new),
        }
    }

    pub fn set_config(&self, config: DnsConfig) {
        if let Ok(mut guard) = self.config.write() {
            *guard = config;
        }
        if let Ok(mut cache) = self.cache.lock() {
            cache.clear();
        }
        if let Ok(mut pref) = self.preferred_bootstrap.lock() {
            pref.clear();
        }
    }

    pub fn config(&self) -> DnsConfig {
        self.config
            .read()
            .map(|g| g.clone())
            .unwrap_or(DnsConfig::System)
    }

    /// Runs a live uncached resolution check against `host` using the active DNS configuration,
    /// returning `(first_ip, elapsed_ms)` for diagnostics in Settings.
    pub async fn test_resolve(&self, host: &str) -> Result<(IpAddr, u64), String> {
        let started = Instant::now();
        let cfg = self.config();
        let ips = match cfg.endpoint() {
            None => resolve_system(host).await?,
            Some(endpoint) => self.query_endpoint_ips(&endpoint, host).await?.0,
        };
        let first = ips
            .into_iter()
            .next()
            .ok_or_else(|| format!("DNS tidak mengembalikan IP untuk '{host}'"))?;
        Ok((first, started.elapsed().as_millis() as u64))
    }

    pub async fn resolve_ips(&self, host: &str) -> Result<Vec<IpAddr>, String> {
        let trimmed = host.trim().trim_end_matches('.');
        let unbracketed = trimmed.trim_start_matches('[').trim_end_matches(']');
        if let Ok(ip) = unbracketed.parse::<IpAddr>() {
            return Ok(vec![ip]);
        }

        let cfg = self.config();
        let Some(endpoint) = cfg.endpoint() else {
            return resolve_system(unbracketed).await;
        };
        if should_bypass_doh(unbracketed) {
            return resolve_system(unbracketed).await;
        }

        let cache_key = (endpoint.cache_key.clone(), unbracketed.to_ascii_lowercase());
        if let Ok(cache) = self.cache.lock() {
            if let Some(entry) = cache.get(&cache_key) {
                if Instant::now() < entry.expires_at && !entry.ips.is_empty() {
                    return Ok(entry.ips.clone());
                }
            }
        }

        let (ips, ttl_secs) = self.query_endpoint_ips(&endpoint, unbracketed).await?;

        let clamped_ttl = ttl_secs.clamp(MIN_TTL_SECS, MAX_TTL_SECS);
        if let Ok(mut cache) = self.cache.lock() {
            if cache.len() > 512 {
                let now = Instant::now();
                cache.retain(|_, v| now < v.expires_at);
            }
            cache.insert(
                cache_key,
                CacheEntry {
                    ips: ips.clone(),
                    expires_at: Instant::now() + Duration::from_secs(clamped_ttl),
                },
            );
        }
        Ok(ips)
    }

    async fn query_endpoint_ips(
        &self,
        endpoint: &DohEndpoint,
        host: &str,
    ) -> Result<(Vec<IpAddr>, u64), String> {
        // Build ordered candidate bootstrap IPs (putting last-known-good IP first).
        let mut candidates: Vec<Option<IpAddr>> = Vec::new();
        if endpoint.bootstrap_host.is_some() && !endpoint.bootstrap_ips.is_empty() {
            let preferred = self
                .preferred_bootstrap
                .lock()
                .ok()
                .and_then(|m| m.get(&endpoint.cache_key).copied());
            if let Some(pref) = preferred {
                candidates.push(Some(pref));
            }
            for &ip in endpoint.bootstrap_ips {
                if Some(ip) != preferred {
                    candidates.push(Some(ip));
                }
            }
        } else {
            candidates.push(None);
        }

        let mut last_err = String::from("gagal menghubungi server DoH");
        for ip_opt in candidates {
            let client = match build_doh_http_client(
                endpoint.bootstrap_host,
                ip_opt,
                self.extra_cert_pem.as_deref(),
            ) {
                Ok(c) => c,
                Err(e) => {
                    last_err = e;
                    continue;
                }
            };
            match query_a_then_aaaa(&client, &endpoint.url, host).await {
                Ok((ips, ttl)) => {
                    if let Some(good_ip) = ip_opt {
                        if let Ok(mut pref) = self.preferred_bootstrap.lock() {
                            pref.insert(endpoint.cache_key.clone(), good_ip);
                        }
                    }
                    return Ok((ips, ttl));
                }
                Err(e) => {
                    last_err = e;
                }
            }
        }
        Err(last_err)
    }
}

impl Resolve for DynamicDohResolver {
    fn resolve(&self, name: Name) -> Resolving {
        let this = self.clone();
        let host = name.as_str().to_string();
        Box::pin(async move {
            let ips = this.resolve_ips(&host).await.map_err(|msg| {
                Box::new(std::io::Error::other(msg)) as Box<dyn std::error::Error + Send + Sync>
            })?;
            let addrs: Vec<SocketAddr> = ips.into_iter().map(|ip| SocketAddr::new(ip, 0)).collect();
            Ok(Box::new(addrs.into_iter()) as Addrs)
        })
    }
}

fn should_bypass_doh(host: &str) -> bool {
    let lower = host.to_ascii_lowercase();
    lower == "localhost"
        || lower.ends_with(".localhost")
        || lower.ends_with(".local")
        || lower.ends_with(".lan")
        || !lower.contains('.')
}

async fn resolve_system(host: &str) -> Result<Vec<IpAddr>, String> {
    let addrs = tokio::net::lookup_host((host, 0))
        .await
        .map_err(|e| format!("resolusi DNS sistem gagal untuk '{host}': {e}"))?;
    let mut ips = Vec::new();
    for sa in addrs {
        if !ips.contains(&sa.ip()) {
            ips.push(sa.ip());
        }
    }
    if ips.is_empty() {
        Err(format!("tidak ada alamat IP untuk '{host}'"))
    } else {
        Ok(ips)
    }
}

async fn query_a_then_aaaa(
    client: &reqwest::Client,
    endpoint_url: &str,
    host: &str,
) -> Result<(Vec<IpAddr>, u64), String> {
    let mut ttl_secs = MAX_TTL_SECS;
    let mut ips = query_doh_record(client, endpoint_url, host, DNS_TYPE_A).await?;
    if let Some(min_ttl) = ips.1 {
        ttl_secs = ttl_secs.min(min_ttl);
    }
    if ips.0.is_empty() {
        let v6 = query_doh_record(client, endpoint_url, host, DNS_TYPE_AAAA).await?;
        ips.0 = v6.0;
        if let Some(min_ttl) = v6.1 {
            ttl_secs = ttl_secs.min(min_ttl);
        }
    }
    if ips.0.is_empty() {
        return Err(format!("DNS DoH tidak menemukan alamat IP untuk '{host}'"));
    }
    Ok((ips.0, ttl_secs))
}

fn build_doh_http_client(
    bootstrap_host: Option<&'static str>,
    bootstrap_ip: Option<IpAddr>,
    extra_cert_pem: Option<&Vec<u8>>,
) -> Result<reqwest::Client, String> {
    let mut builder = reqwest::Client::builder()
        .timeout(Duration::from_secs(5))
        .connect_timeout(Duration::from_millis(2500));
    if let (Some(host), Some(ip)) = (bootstrap_host, bootstrap_ip) {
        builder = builder.resolve(host, SocketAddr::new(ip, 443));
    }
    if let Some(pem) = extra_cert_pem {
        if let Ok(certs) = Certificate::from_pem_bundle(pem) {
            for cert in certs {
                builder = builder.add_root_certificate(cert);
            }
        }
    }
    builder
        .build()
        .map_err(|e| format!("gagal membuat klien DoH: {e}"))
}

async fn query_doh_record(
    client: &reqwest::Client,
    endpoint_url: &str,
    host: &str,
    qtype: u16,
) -> Result<(Vec<IpAddr>, Option<u64>), String> {
    use base64::Engine;
    let packet = encode_dns_query(host, qtype)?;
    let post_res = client
        .post(endpoint_url)
        .header("Content-Type", "application/dns-message")
        .header("Accept", "application/dns-message")
        .body(packet.clone())
        .send()
        .await;

    let resp = match post_res {
        Ok(r) if r.status().is_success() => r,
        Ok(r) if r.status().as_u16() == 405 || r.status().as_u16() == 400 => {
            // Fallback to RFC 8484 GET ?dns=<base64url-no-pad> if POST is rejected.
            let encoded = base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(&packet);
            let sep = if endpoint_url.contains('?') { '&' } else { '?' };
            let get_url = format!("{endpoint_url}{sep}dns={encoded}");
            let r2 = client
                .get(&get_url)
                .header("Accept", "application/dns-message")
                .send()
                .await
                .map_err(|e| format!("permintaan DoH GET ke {endpoint_url} gagal: {e}"))?;
            if !r2.status().is_success() {
                return Err(format!(
                    "server DoH mengembalikan HTTP {}",
                    r2.status().as_u16()
                ));
            }
            r2
        }
        Ok(r) => {
            return Err(format!(
                "server DoH mengembalikan HTTP {}",
                r.status().as_u16()
            ));
        }
        Err(e) => {
            return Err(format!("permintaan DoH ke {endpoint_url} gagal: {e}"));
        }
    };
    let body = resp
        .bytes()
        .await
        .map_err(|e| format!("gagal membaca respons DoH: {e}"))?;
    parse_dns_response(&body)
}

/// Encodes an RFC 1035 standard recursive DNS query packet for `host` and `qtype`.
pub fn encode_dns_query(host: &str, qtype: u16) -> Result<Vec<u8>, String> {
    let mut buf = Vec::with_capacity(64);
    // Header: ID=0 (RFC 8484), Flags=0x0100 (RD=1), QDCOUNT=1, AN/NS/AR=0.
    buf.extend_from_slice(&[
        0x00, 0x00, 0x01, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    ]);
    for label in host.trim_end_matches('.').split('.') {
        let bytes = label.as_bytes();
        if bytes.is_empty() || bytes.len() > 63 {
            return Err(format!("nama domain tidak valid: '{host}'"));
        }
        buf.push(bytes.len() as u8);
        buf.extend_from_slice(bytes);
    }
    buf.push(0); // root label
    buf.extend_from_slice(&qtype.to_be_bytes());
    buf.extend_from_slice(&DNS_CLASS_IN.to_be_bytes());
    Ok(buf)
}

/// Parses an RFC 1035 DNS wire response, returning `(resolved_ips, min_ttl_secs)`.
pub fn parse_dns_response(pkt: &[u8]) -> Result<(Vec<IpAddr>, Option<u64>), String> {
    if pkt.len() < 12 {
        return Err("paket respons DNS terlalu pendek".to_string());
    }
    let rcode = pkt[3] & 0x0F;
    if rcode != 0 && rcode != 3 {
        return Err(format!("server DoH mengembalikan kode DNS {rcode}"));
    }
    let qdcount = u16::from_be_bytes([pkt[4], pkt[5]]) as usize;
    let ancount = u16::from_be_bytes([pkt[6], pkt[7]]) as usize;

    let mut pos = 12usize;
    for _ in 0..qdcount {
        pos = skip_dns_name(pkt, pos)?;
        if pos + 4 > pkt.len() {
            return Err("bagian question DNS terpotong".to_string());
        }
        pos += 4; // QTYPE + QCLASS
    }

    let mut ips = Vec::new();
    let mut min_ttl: Option<u64> = None;
    for _ in 0..ancount {
        pos = skip_dns_name(pkt, pos)?;
        if pos + 10 > pkt.len() {
            break;
        }
        let rtype = u16::from_be_bytes([pkt[pos], pkt[pos + 1]]);
        let ttl = u64::from(u32::from_be_bytes([
            pkt[pos + 4],
            pkt[pos + 5],
            pkt[pos + 6],
            pkt[pos + 7],
        ]));
        let rdlen = u16::from_be_bytes([pkt[pos + 8], pkt[pos + 9]]) as usize;
        pos += 10;
        if pos + rdlen > pkt.len() {
            break;
        }
        let rdata = &pkt[pos..pos + rdlen];
        pos += rdlen;

        match (rtype, rdlen) {
            (DNS_TYPE_A, 4) => {
                let ip = IpAddr::V4(Ipv4Addr::new(rdata[0], rdata[1], rdata[2], rdata[3]));
                if !ips.contains(&ip) {
                    ips.push(ip);
                }
                min_ttl = Some(min_ttl.map_or(ttl, |cur| cur.min(ttl)));
            }
            (DNS_TYPE_AAAA, 16) => {
                let mut octets = [0u8; 16];
                octets.copy_from_slice(rdata);
                let ip = IpAddr::V6(Ipv6Addr::from(octets));
                if !ips.contains(&ip) {
                    ips.push(ip);
                }
                min_ttl = Some(min_ttl.map_or(ttl, |cur| cur.min(ttl)));
            }
            _ => {}
        }
    }
    Ok((ips, min_ttl))
}

fn skip_dns_name(pkt: &[u8], mut pos: usize) -> Result<usize, String> {
    let mut steps = 0usize;
    loop {
        if pos >= pkt.len() || steps > 128 {
            return Err("nama domain dalam respons DNS tidak valid".to_string());
        }
        steps += 1;
        let len = pkt[pos];
        if len == 0 {
            return Ok(pos + 1);
        }
        if (len & 0xC0) == 0xC0 {
            if pos + 2 > pkt.len() {
                return Err("pointer kompresi DNS terpotong".to_string());
            }
            return Ok(pos + 2);
        }
        pos += 1 + usize::from(len);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encodes_and_parses_dns_wire_records() {
        let query = encode_dns_query("example.com", DNS_TYPE_A).expect("encode");
        assert_eq!(query.len(), 29);
        assert_eq!(&query[12..25], b"\x07example\x03com\x00");

        // Build synthetic DNS response echoing question + 1 compressed A record (93.184.216.34, TTL 300).
        let mut resp = query.clone();
        resp[2] = 0x81;
        resp[3] = 0x80; // QR=1, RD=1, RA=1, NOERROR
        resp[7] = 0x01; // ANCOUNT = 1
        resp.extend_from_slice(&[0xC0, 0x0C]); // Name pointer -> offset 12
        resp.extend_from_slice(&DNS_TYPE_A.to_be_bytes());
        resp.extend_from_slice(&DNS_CLASS_IN.to_be_bytes());
        resp.extend_from_slice(&300u32.to_be_bytes());
        resp.extend_from_slice(&4u16.to_be_bytes());
        resp.extend_from_slice(&[93, 184, 216, 34]);

        let (ips, ttl) = parse_dns_response(&resp).expect("parse");
        assert_eq!(ips, vec![IpAddr::V4(Ipv4Addr::new(93, 184, 216, 34))]);
        assert_eq!(ttl, Some(300));
    }

    #[test]
    fn maps_settings_to_unfiltered_dns_configs() {
        assert_eq!(DnsConfig::from_setting("system", None), DnsConfig::System);
        assert_eq!(
            DnsConfig::from_setting("cloudflare", None),
            DnsConfig::Cloudflare
        );
        assert_eq!(DnsConfig::from_setting("google", None), DnsConfig::Google);
        assert_eq!(
            DnsConfig::from_setting("quad9", None),
            DnsConfig::Quad9Unsecured
        );
        assert_eq!(
            DnsConfig::from_setting("adguard", None),
            DnsConfig::AdGuardUnfiltered
        );
        assert_eq!(DnsConfig::from_setting("dnssb", None), DnsConfig::DnsSb);
        assert_eq!(
            DnsConfig::from_setting("custom", Some("https://dns.example/dns-query")),
            DnsConfig::Custom("https://dns.example/dns-query".to_string())
        );
        // Reject invalid custom URLs safely back to system default.
        assert_eq!(
            DnsConfig::from_setting("custom", Some("not-a-url")),
            DnsConfig::System
        );
    }

    #[test]
    fn resolves_hostname_over_mock_loopback_doh_endpoint() {
        use std::io::{Read, Write};
        use std::net::TcpListener;

        let listener = TcpListener::bind("127.0.0.1:0").expect("bind mock doh");
        let port = listener.local_addr().expect("addr").port();
        let server = std::thread::spawn(move || {
            if let Ok((mut sock, _)) = listener.accept() {
                let mut buf = [0u8; 2048];
                let n = sock.read(&mut buf).unwrap_or(0);
                // Find HTTP body after \r\n\r\n
                let body_start = buf[..n]
                    .windows(4)
                    .position(|w| w == b"\r\n\r\n")
                    .map(|p| p + 4)
                    .unwrap_or(n);
                let mut dns_resp = buf[body_start..n].to_vec();
                if dns_resp.len() >= 12 {
                    dns_resp[2] = 0x81;
                    dns_resp[3] = 0x80;
                    dns_resp[7] = 1;
                    dns_resp.extend_from_slice(&[
                        0xC0, 0x0C, 0, 1, 0, 1, 0, 0, 1, 44, 0, 4, 127, 0, 0, 1,
                    ]);
                }
                let header = format!(
                    "HTTP/1.1 200 OK\r\nContent-Type: application/dns-message\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                    dns_resp.len()
                );
                let _ = sock.write_all(header.as_bytes());
                let _ = sock.write_all(&dns_resp);
            }
        });

        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .expect("rt");
        let resolver = DynamicDohResolver::new(
            DnsConfig::Custom(format!("http://127.0.0.1:{port}/dns-query")),
            None,
        );
        let ips = rt
            .block_on(resolver.resolve_ips("demo.lumen.test"))
            .expect("resolve via doh");
        assert_eq!(ips, vec![IpAddr::V4(Ipv4Addr::LOCALHOST)]);
        let _ = server.join();
    }
}
