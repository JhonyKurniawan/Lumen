pub mod doh;
pub mod proxy;

use std::collections::{HashMap, HashSet};
use std::sync::{Arc, Mutex, OnceLock, RwLock};
use std::time::{Duration, Instant};

use base64::Engine;
use doh::{DnsConfig, DynamicDohResolver};
use lumen_model::{HttpRequest, HttpResponse};
use proxy::DohLoopbackProxy;
use reqwest::blocking::Client;
use reqwest::cookie::{CookieStore, Jar};
use reqwest::header::{HeaderMap, HeaderName, HeaderValue};
use reqwest::{Certificate, Method};
use thiserror::Error;
use url::Url;

const DEFAULT_USER_AGENT: &str =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";

/// Optional host-registered native WebView fetch delegate (Windows WebView2).
/// Invoked ONLY when an extension has an active user-verified WebView session AND
/// a direct `reqwest` call receives a Cloudflare TLS-bound 403/503 challenge.
pub type NativeWebViewFetchFn = Arc<dyn Fn(&HttpRequest) -> Option<HttpResponse> + Send + Sync>;

static NATIVE_WEBVIEW_FETCHER: OnceLock<RwLock<Option<NativeWebViewFetchFn>>> = OnceLock::new();

fn native_fetcher_cell() -> &'static RwLock<Option<NativeWebViewFetchFn>> {
    NATIVE_WEBVIEW_FETCHER.get_or_init(|| RwLock::new(None))
}

pub fn register_native_webview_fetcher(fetcher: NativeWebViewFetchFn) {
    if let Ok(mut guard) = native_fetcher_cell().write() {
        *guard = Some(fetcher);
    }
}

/// Registers an authenticated loopback HTTP bridge (used by Android `AndroidWebViewFetcher`)
/// as the native WebView session delegate for user-verified extensions.
pub fn register_loopback_webview_fetcher(port: u16, token: String) -> Result<(), String> {
    let clean_token = token.trim().to_string();
    if port == 0 || clean_token.is_empty() {
        return Err("konfigurasi bridge WebView Android tidak valid".to_string());
    }
    let endpoint = format!("http://127.0.0.1:{port}/fetch");
    register_native_webview_fetcher(Arc::new(move |req: &HttpRequest| {
        let client = Client::builder()
            .no_proxy()
            .connect_timeout(Duration::from_secs(3))
            .timeout(Duration::from_secs(24))
            .build()
            .ok()?;
        let resp = client
            .post(&endpoint)
            .header("X-Lumen-Token", &clean_token)
            .json(req)
            .send()
            .ok()?;
        if !resp.status().is_success() {
            return None;
        }
        resp.json::<HttpResponse>().ok()
    }));
    Ok(())
}

#[cfg(test)]
static FETCHER_TEST_LOCK: Mutex<()> = Mutex::new(());

#[cfg(test)]
fn clear_native_webview_fetcher() {
    if let Ok(mut guard) = native_fetcher_cell().write() {
        *guard = None;
    }
}

#[derive(Debug, Error)]
pub enum NetError {
    #[error("URL tidak valid: {0}")]
    InvalidUrl(#[from] url::ParseError),
    #[error("metode HTTP tidak valid: {0}")]
    InvalidMethod(String),
    #[error("header HTTP tidak valid: {0}")]
    InvalidHeader(String),
    #[error("permintaan HTTP gagal: {0}")]
    Http(#[from] reqwest::Error),
    #[error("{0}")]
    NetworkHint(String),
    #[error("kesalahan internal lock: {0}")]
    Lock(String),
}

#[derive(Clone)]
pub struct NetClient {
    default_client: Arc<RwLock<Client>>,
    dns_resolver: DynamicDohResolver,
    doh_proxy: Arc<Mutex<Option<DohLoopbackProxy>>>,
    ext_jars: Arc<Mutex<HashMap<String, Arc<Jar>>>>,
    ext_user_agents: Arc<Mutex<HashMap<String, String>>>,
    webview_verified_exts: Arc<Mutex<HashSet<String>>>,
    host_last_req: Arc<Mutex<HashMap<String, Instant>>>,
    min_interval: Duration,
    timeout: Duration,
    extra_cert_pem: Option<Vec<u8>>,
}

impl NetClient {
    pub fn new() -> Result<Self, NetError> {
        let extra_cert_pem = load_env_ca_cert();
        let timeout = Duration::from_secs(12);
        let dns_resolver = DynamicDohResolver::new(DnsConfig::System, extra_cert_pem.clone());
        let default_client = build_client(
            None,
            timeout,
            extra_cert_pem.as_deref(),
            &dns_resolver,
            DEFAULT_USER_AGENT,
        )?;
        Ok(Self {
            default_client: Arc::new(RwLock::new(default_client)),
            dns_resolver,
            doh_proxy: Arc::new(Mutex::new(None)),
            ext_jars: Arc::new(Mutex::new(HashMap::new())),
            ext_user_agents: Arc::new(Mutex::new(HashMap::new())),
            webview_verified_exts: Arc::new(Mutex::new(HashSet::new())),
            host_last_req: Arc::new(Mutex::new(HashMap::new())),
            min_interval: Duration::from_millis(120),
            timeout,
            extra_cert_pem,
        })
    }

    pub fn set_dns_config(&self, config: DnsConfig) {
        self.dns_resolver.set_config(config);
        // Drop any pooled keep-alive connections resolved under the previous DNS server.
        if let Ok(rebuilt) = build_client(
            None,
            self.timeout,
            self.extra_cert_pem.as_deref(),
            &self.dns_resolver,
            DEFAULT_USER_AGENT,
        ) {
            if let Ok(mut guard) = self.default_client.write() {
                *guard = rebuilt;
            }
        }
    }

    pub fn dns_config(&self) -> DnsConfig {
        self.dns_resolver.config()
    }

    pub fn test_dns_connection(&self, test_host: &str) -> Result<(String, u64), String> {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .map_err(|e| format!("gagal membuat runtime uji DNS: {e}"))?;
        let (ip, ms) = rt.block_on(self.dns_resolver.test_resolve(test_host))?;
        Ok((ip.to_string(), ms))
    }

    /// Returns a loopback HTTP proxy URL (`http://127.0.0.1:<port>`) backed by the active DoH
    /// resolver when a non-system DNS provider is selected; returns `None` in system-DNS mode.
    pub fn playback_http_proxy(&self) -> Option<String> {
        if self.dns_resolver.config().is_system() {
            return None;
        }
        let mut guard = self.doh_proxy.lock().ok()?;
        if guard.is_none() {
            match DohLoopbackProxy::start(self.dns_resolver.clone()) {
                Ok(proxy) => *guard = Some(proxy),
                Err(_) => return None,
            }
        }
        guard.as_ref().map(DohLoopbackProxy::proxy_url)
    }

    pub fn set_extension_user_agent(&self, ext_id: &str, user_agent: Option<&str>) {
        if let Ok(mut map) = self.ext_user_agents.lock() {
            match user_agent.map(str::trim).filter(|s| !s.is_empty()) {
                Some(ua) => {
                    map.insert(ext_id.to_string(), ua.to_string());
                }
                None => {
                    map.remove(ext_id);
                }
            }
        }
    }

    pub fn extension_user_agent(&self, ext_id: &str) -> String {
        self.ext_user_agents
            .lock()
            .ok()
            .and_then(|map| map.get(ext_id).cloned())
            .unwrap_or_else(|| DEFAULT_USER_AGENT.to_string())
    }

    pub fn set_extension_webview_verified(&self, ext_id: &str, verified: bool) {
        if let Ok(mut set) = self.webview_verified_exts.lock() {
            if verified {
                set.insert(ext_id.to_string());
            } else {
                set.remove(ext_id);
            }
        }
    }

    pub fn is_extension_webview_verified(&self, ext_id: &str) -> bool {
        self.webview_verified_exts
            .lock()
            .ok()
            .is_some_and(|set| set.contains(ext_id))
    }

    pub fn fetch_bytes(&self, url: &str) -> Result<Vec<u8>, NetError> {
        let parsed = Url::parse(url)?;
        self.throttle_host(&parsed)?;
        let client = self
            .default_client
            .read()
            .map_err(|e| NetError::Lock(e.to_string()))?
            .clone();
        let resp = client.get(parsed).send()?.error_for_status()?;
        Ok(resp.bytes()?.to_vec())
    }

    pub fn streaming_client(&self) -> Result<Client, NetError> {
        let mut builder = Client::builder()
            .user_agent(DEFAULT_USER_AGENT)
            .connect_timeout(Duration::from_secs(20))
            .redirect(reqwest::redirect::Policy::limited(10))
            .dns_resolver(Arc::new(self.dns_resolver.clone()));
        if let Some(pem) = self.extra_cert_pem.as_deref() {
            if let Ok(certs) = Certificate::from_pem_bundle(pem) {
                for cert in certs {
                    builder = builder.add_root_certificate(cert);
                }
            }
        }
        Ok(builder.build()?)
    }

    pub fn set_session_cookies(
        &self,
        ext_id: &str,
        domain_url: &str,
        cookies: &[(String, String)],
    ) -> Result<(), NetError> {
        let url = Url::parse(domain_url)?;
        let jar = self.jar_for(ext_id)?;
        for (name, value) in cookies {
            jar.add_cookie_str(&format!("{name}={value}"), &url);
        }
        Ok(())
    }

    pub fn clear_session_cookies(&self, ext_id: &str) -> Result<(), NetError> {
        let mut jars = self
            .ext_jars
            .lock()
            .map_err(|e| NetError::Lock(e.to_string()))?;
        jars.remove(ext_id);
        Ok(())
    }

    /// Returns the `Cookie` header value stored in `ext_id`'s cookie jar for `url`, if any.
    pub fn cookie_header_for_extension(&self, ext_id: &str, url: &str) -> Option<String> {
        let parsed = Url::parse(url).ok()?;
        let jar = {
            let jars = self.ext_jars.lock().ok()?;
            jars.get(ext_id).cloned()?
        };
        let header_val = jar.cookies(&parsed)?;
        let raw = header_val.to_str().ok()?.trim();
        if raw.is_empty() {
            None
        } else {
            Some(raw.to_string())
        }
    }

    /// Performs a single non-redirecting `Range: bytes=0-0` probe using `ext_id`'s cookie jar.
    /// If the server responds with an explicit HTTP `3xx` redirect to an `http(s)://` target
    /// (e.g. origin gate -> direct media CDN), returns the resolved target URL.
    /// Never attempts to bypass 403/503/anti-bot responses; returns `None` on any non-redirect.
    pub fn resolve_redirect_for_extension(
        &self,
        ext_id: &str,
        url: &str,
        headers: &[(String, String)],
    ) -> Option<String> {
        let parsed = Url::parse(url).ok()?;
        if !matches!(parsed.scheme(), "http" | "https") {
            return None;
        }
        let jar = self.jar_for(ext_id).ok()?;
        let ua = self.extension_user_agent(ext_id);
        let mut builder = Client::builder()
            .user_agent(&ua)
            .timeout(Duration::from_secs(8))
            .redirect(reqwest::redirect::Policy::none())
            .cookie_provider(jar)
            .dns_resolver(Arc::new(self.dns_resolver.clone()));
        if let Some(pem) = self.extra_cert_pem.as_deref() {
            if let Ok(certs) = Certificate::from_pem_bundle(pem) {
                for cert in certs {
                    builder = builder.add_root_certificate(cert);
                }
            }
        }
        let client = builder.build().ok()?;
        let mut hmap = HeaderMap::new();
        for (k, v) in headers {
            if k.eq_ignore_ascii_case("cookie") {
                continue;
            }
            if let (Ok(name), Ok(val)) = (
                HeaderName::from_bytes(k.as_bytes()),
                HeaderValue::from_str(v),
            ) {
                hmap.insert(name, val);
            }
        }
        hmap.insert(
            HeaderName::from_static("range"),
            HeaderValue::from_static("bytes=0-0"),
        );

        let resp = client.get(parsed.clone()).headers(hmap).send().ok()?;
        if !resp.status().is_redirection() {
            return None;
        }
        let loc = resp.headers().get("location")?.to_str().ok()?.trim();
        let resolved = parsed.join(loc).ok()?;
        if matches!(resolved.scheme(), "http" | "https") && resolved.as_str() != url {
            Some(resolved.to_string())
        } else {
            None
        }
    }

    pub fn fetch_for_extension(
        &self,
        ext_id: &str,
        req: &HttpRequest,
    ) -> Result<HttpResponse, NetError> {
        let parsed = Url::parse(&req.url)?;
        self.throttle_host(&parsed)?;

        let jar = self.jar_for(ext_id)?;
        let ua = self.extension_user_agent(ext_id);
        let client = build_client(
            Some(jar),
            self.timeout,
            self.extra_cert_pem.as_deref(),
            &self.dns_resolver,
            &ua,
        )?;

        let method = Method::from_bytes(req.method.trim().to_ascii_uppercase().as_bytes())
            .map_err(|_| NetError::InvalidMethod(req.method.clone()))?;

        let mut headers = HeaderMap::new();
        for (k, v) in &req.headers {
            let name = HeaderName::from_bytes(k.as_bytes())
                .map_err(|e| NetError::InvalidHeader(format!("{k}: {e}")))?;
            let val = HeaderValue::from_str(v)
                .map_err(|e| NetError::InvalidHeader(format!("{k}: {e}")))?;
            headers.insert(name, val);
        }

        let target_host = parsed.host_str().unwrap_or("").to_string();
        let mut builder = client.request(method, parsed).headers(headers);
        if let Some(body) = &req.body {
            builder = builder.body(body.clone());
        }

        let resp = match builder.send() {
            Ok(r) => r,
            Err(err) => {
                if (err.is_timeout() || err.is_connect())
                    && !self.dns_resolver.config().is_system()
                    && !target_host.is_empty()
                {
                    return Err(NetError::NetworkHint(format!(
                        "koneksi ke {target_host} timeout/ditolak (DNS DoH aktif; kemungkinan ISP memblokir SNI/IP situs ini, coba pakai VPN/WARP)"
                    )));
                }
                return Err(NetError::Http(err));
            }
        };
        let status = resp.status().as_u16();
        let final_url = resp.url().to_string();
        let resp_headers: Vec<(String, String)> = resp
            .headers()
            .iter()
            .filter_map(|(k, v)| {
                v.to_str()
                    .ok()
                    .map(|val| (k.as_str().to_string(), val.to_string()))
            })
            .collect();
        let raw = resp.bytes()?;

        let (body, body_base64) = match String::from_utf8(raw.to_vec()) {
            Ok(text) => (text, None),
            Err(_) => (
                String::new(),
                Some(base64::engine::general_purpose::STANDARD.encode(&raw)),
            ),
        };

        if looks_like_cf_challenge(status, &resp_headers, &body)
            && self.is_extension_webview_verified(ext_id)
        {
            let fetcher_opt = native_fetcher_cell().read().ok().and_then(|g| g.clone());
            if let Some(fetcher) = fetcher_opt {
                if let Some(wv_resp) = fetcher(req) {
                    return Ok(wv_resp);
                }
            }
        }

        Ok(HttpResponse {
            status,
            headers: resp_headers,
            body,
            body_base64,
            final_url,
        })
    }

    fn jar_for(&self, ext_id: &str) -> Result<Arc<Jar>, NetError> {
        let mut jars = self
            .ext_jars
            .lock()
            .map_err(|e| NetError::Lock(e.to_string()))?;
        let jar = jars
            .entry(ext_id.to_string())
            .or_insert_with(|| Arc::new(Jar::default()));
        Ok(Arc::clone(jar))
    }

    fn throttle_host(&self, url: &Url) -> Result<(), NetError> {
        let Some(host) = url.host_str().map(str::to_string) else {
            return Ok(());
        };
        let wait = {
            let mut map = self
                .host_last_req
                .lock()
                .map_err(|e| NetError::Lock(e.to_string()))?;
            let now = Instant::now();
            if let Some(prev) = map.get(&host) {
                let elapsed = now.saturating_duration_since(*prev);
                if elapsed < self.min_interval {
                    let remaining = self.min_interval - elapsed;
                    map.insert(host, now + remaining);
                    Some(remaining)
                } else {
                    map.insert(host, now);
                    None
                }
            } else {
                map.insert(host, now);
                None
            }
        };
        if let Some(delay) = wait {
            std::thread::sleep(delay);
        }
        Ok(())
    }
}

fn build_client(
    jar: Option<Arc<Jar>>,
    timeout: Duration,
    extra_cert_pem: Option<&[u8]>,
    dns_resolver: &DynamicDohResolver,
    user_agent: &str,
) -> Result<Client, NetError> {
    let mut builder = Client::builder()
        .user_agent(user_agent)
        .connect_timeout(Duration::from_secs(7))
        .timeout(timeout)
        .redirect(reqwest::redirect::Policy::limited(10))
        .dns_resolver(Arc::new(dns_resolver.clone()));
    if let Some(jar) = jar {
        builder = builder.cookie_provider(jar);
    }
    if let Some(pem) = extra_cert_pem {
        if let Ok(certs) = Certificate::from_pem_bundle(pem) {
            for cert in certs {
                builder = builder.add_root_certificate(cert);
            }
        }
    }
    Ok(builder.build()?)
}

fn looks_like_cf_challenge(status: u16, headers: &[(String, String)], body: &str) -> bool {
    if status != 403 && status != 503 {
        return false;
    }
    let has_cf_header = headers.iter().any(|(k, v)| {
        k.eq_ignore_ascii_case("cf-mitigated") && v.to_ascii_lowercase().contains("challenge")
    });
    if has_cf_header {
        return true;
    }
    let is_cf_server = headers.iter().any(|(k, v)| {
        k.eq_ignore_ascii_case("server") && v.to_ascii_lowercase().contains("cloudflare")
    });
    let lower = body.to_ascii_lowercase();
    let has_challenge_marker = lower.contains("just a moment")
        || lower.contains("challenge-platform")
        || lower.contains("cf-browser-verification")
        || lower.contains("__cf_chl_")
        || lower.contains("cf-turnstile")
        || lower.contains("checking your browser")
        || lower.contains("attention required")
        || lower.contains("verify you are human")
        || lower.contains("ddos-guard");
    if has_challenge_marker && (lower.contains("cloudflare") || is_cf_server || lower.contains("ddos-guard") || lower.contains("__cf_chl_") || lower.contains("challenge-platform")) {
        return true;
    }
    is_cf_server && (lower.contains("<title>") && has_challenge_marker)
}

fn load_env_ca_cert() -> Option<Vec<u8>> {
    let path = std::env::var_os("SSL_CERT_FILE").or_else(|| std::env::var_os("CURL_CA_BUNDLE"))?;
    std::fs::read(path).ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn broad_cf_challenge_detection_covers_turnstile_and_ignores_200() {
        assert!(looks_like_cf_challenge(
            403,
            &[("server".to_string(), "cloudflare".to_string())],
            "<html><title>Attention Required!</title><body>cf-turnstile</body></html>",
        ));
        assert!(looks_like_cf_challenge(
            503,
            &[],
            "<html><body>Checking your browser before accessing... __cf_chl_tk</body></html>",
        ));
        assert!(!looks_like_cf_challenge(
            200,
            &[("server".to_string(), "cloudflare".to_string())],
            "<html><title>Daftar Anime - Samehadaku</title></html>",
        ));
    }

    #[test]
    fn constructs_net_client_and_manages_extension_cookies() {
        let client = NetClient::new().expect("create net client");
        client
            .set_session_cookies(
                "otakudesu",
                "https://otakudesu.blog/",
                &[("session_id".to_string(), "abc123".to_string())],
            )
            .expect("set cookies");
        let hdr = client
            .cookie_header_for_extension("otakudesu", "https://otakudesu.blog/video/1.mp4")
            .expect("cookie header present");
        assert!(hdr.contains("session_id=abc123"));
        // Cookies must NOT leak to unrelated third-party CDN hosts.
        assert!(client
            .cookie_header_for_extension("otakudesu", "https://cdn.other.example/1.mp4")
            .is_none());
        client
            .clear_session_cookies("otakudesu")
            .expect("clear cookies");
        assert!(client
            .cookie_header_for_extension("otakudesu", "https://otakudesu.blog/video/1.mp4")
            .is_none());
    }

    #[test]
    fn resolves_302_redirect_without_bypassing_errors() {
        use std::io::{Read, Write};
        use std::net::TcpListener;

        let listener = TcpListener::bind("127.0.0.1:0").expect("bind loopback");
        let addr = listener.local_addr().expect("addr");
        let handle = std::thread::spawn(move || {
            for _ in 0..2 {
                if let Ok((mut sock, _)) = listener.accept() {
                    let mut buf = [0u8; 1024];
                    let n = sock.read(&mut buf).unwrap_or(0);
                    let req = String::from_utf8_lossy(&buf[..n]);
                    let resp = if req.starts_with("GET /get_file/ok") {
                        "HTTP/1.1 302 Found\r\nLocation: https://cdn.example.test/direct.mp4\r\nContent-Length: 0\r\n\r\n"
                    } else {
                        "HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n"
                    };
                    let _ = sock.write_all(resp.as_bytes());
                }
            }
        });

        let client = NetClient::new().expect("client");
        let resolved = client.resolve_redirect_for_extension(
            "rule34video",
            &format!("http://{addr}/get_file/ok"),
            &[(
                "Referer".to_string(),
                "https://rule34video.com/".to_string(),
            )],
        );
        assert_eq!(
            resolved.as_deref(),
            Some("https://cdn.example.test/direct.mp4")
        );

        let blocked = client.resolve_redirect_for_extension(
            "rule34video",
            &format!("http://{addr}/get_file/denied"),
            &[],
        );
        assert!(blocked.is_none());
        let _ = handle.join();
    }

    #[test]
    fn uses_native_webview_fetcher_only_when_extension_is_user_verified() {
        let _guard = FETCHER_TEST_LOCK.lock().expect("lock");
        use std::io::{Read, Write};
        use std::net::TcpListener;

        let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
        let addr = listener.local_addr().expect("addr");
        let handle = std::thread::spawn(move || {
            for _ in 0..2 {
                if let Ok((mut sock, _)) = listener.accept() {
                    let mut buf = [0u8; 1024];
                    let _ = sock.read(&mut buf);
                    let body = "<html><title>Just a moment...</title>cloudflare</html>";
                    let resp = format!(
                        "HTTP/1.1 403 Forbidden\r\ncf-mitigated: challenge\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                        body.len()
                    );
                    let _ = sock.write_all(resp.as_bytes());
                }
            }
        });

        register_native_webview_fetcher(Arc::new(|req| {
            Some(HttpResponse {
                status: 200,
                headers: vec![],
                body: "verified-webview-html".to_string(),
                body_base64: None,
                final_url: req.url.clone(),
            })
        }));

        let client = NetClient::new().expect("client");
        let req = HttpRequest {
            method: "GET".to_string(),
            url: format!("http://{addr}/page"),
            headers: vec![],
            body: None,
        };

        // Before user verification: returns raw 403 challenge without calling native fetcher.
        let unverified = client
            .fetch_for_extension("samehadaku", &req)
            .expect("req1");
        assert_eq!(unverified.status, 403);

        // After user completes WebView verification: falls back to the user's WebView session.
        client.set_extension_webview_verified("samehadaku", true);
        let verified = client
            .fetch_for_extension("samehadaku", &req)
            .expect("req2");
        assert_eq!(verified.status, 200);
        assert_eq!(verified.body, "verified-webview-html");

        clear_native_webview_fetcher();
        let _ = handle.join();
    }

    #[test]
    fn loopback_webview_fetcher_authenticates_with_token_and_returns_html() {
        let _guard = FETCHER_TEST_LOCK.lock().expect("lock");
        use std::io::{Read, Write};
        use std::net::TcpListener;

        let target = TcpListener::bind("127.0.0.1:0").expect("bind target");
        let target_addr = target.local_addr().expect("addr");
        let target_thread = std::thread::spawn(move || {
            if let Ok((mut sock, _)) = target.accept() {
                let mut buf = [0u8; 1024];
                let _ = sock.read(&mut buf);
                let body = "<html><title>Just a moment...</title>cloudflare</html>";
                let resp = format!(
                    "HTTP/1.1 403 Forbidden\r\ncf-mitigated: challenge\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                    body.len()
                );
                let _ = sock.write_all(resp.as_bytes());
            }
        });

        let bridge = TcpListener::bind("127.0.0.1:0").expect("bind bridge");
        let bridge_port = bridge.local_addr().expect("addr").port();
        let bridge_thread = std::thread::spawn(move || {
            if let Ok((mut sock, _)) = bridge.accept() {
                let mut buf = [0u8; 4096];
                let n = sock.read(&mut buf).unwrap_or(0);
                let raw = String::from_utf8_lossy(&buf[..n]);
                let ok_token = raw
                    .to_ascii_lowercase()
                    .contains("x-lumen-token: secret-tok");
                let json = if ok_token {
                    r#"{"status":200,"headers":[],"body":"android-webview-ok","body_base64":null,"final_url":"http://127.0.0.1/ok"}"#
                } else {
                    ""
                };
                let status = if ok_token {
                    "200 OK"
                } else {
                    "401 Unauthorized"
                };
                let resp = format!(
                    "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{json}",
                    json.len()
                );
                let _ = sock.write_all(resp.as_bytes());
            }
        });

        register_loopback_webview_fetcher(bridge_port, "secret-tok".to_string())
            .expect("register loopback");
        let client = NetClient::new().expect("client");
        client.set_extension_webview_verified("samehadaku", true);
        let res = client
            .fetch_for_extension(
                "samehadaku",
                &HttpRequest {
                    method: "GET".to_string(),
                    url: format!("http://{target_addr}/page"),
                    headers: vec![],
                    body: None,
                },
            )
            .expect("fetch");
        assert_eq!(res.status, 200);
        assert_eq!(res.body, "android-webview-ok");

        clear_native_webview_fetcher();
        let _ = target_thread.join();
        let _ = bridge_thread.join();
    }
}
