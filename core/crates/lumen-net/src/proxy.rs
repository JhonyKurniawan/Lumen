use std::net::SocketAddr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::Duration;

use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::{TcpListener, TcpStream};
use tokio::runtime::Runtime;

use crate::doh::DynamicDohResolver;

const MAX_HEADER_BYTES: usize = 16 * 1024;
const CONNECT_TIMEOUT: Duration = Duration::from_secs(12);

/// Lightweight local loopback HTTP `CONNECT` + forward proxy backed by `DynamicDohResolver`.
///
/// Used exclusively by the embedded video player (`libmpv`) when the user activates an in-app
/// DNS-over-HTTPS provider so online MP4/HLS streams also resolve through DoH without touching
/// TLS certificates (raw TCP tunnel for HTTPS `CONNECT`).
pub struct DohLoopbackProxy {
    port: u16,
    shutdown: Arc<AtomicBool>,
    _runtime: Runtime,
}

impl DohLoopbackProxy {
    pub fn start(resolver: DynamicDohResolver) -> Result<Self, std::io::Error> {
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .thread_name("lumen-doh-proxy")
            .enable_all()
            .build()?;

        let listener = runtime.block_on(TcpListener::bind("127.0.0.1:0"))?;
        let port = listener.local_addr()?.port();
        let shutdown = Arc::new(AtomicBool::new(false));

        let flag = Arc::clone(&shutdown);
        runtime.spawn(async move {
            loop {
                if flag.load(Ordering::Relaxed) {
                    break;
                }
                match tokio::time::timeout(Duration::from_millis(250), listener.accept()).await {
                    Ok(Ok((stream, _))) => {
                        if flag.load(Ordering::Relaxed) {
                            break;
                        }
                        let res = resolver.clone();
                        tokio::spawn(async move {
                            let _ = handle_client(stream, res).await;
                        });
                    }
                    Ok(Err(_)) => break,
                    Err(_) => {}
                }
            }
        });

        Ok(Self {
            port,
            shutdown,
            _runtime: runtime,
        })
    }

    pub fn proxy_url(&self) -> String {
        format!("http://127.0.0.1:{}", self.port)
    }
}

impl Drop for DohLoopbackProxy {
    fn drop(&mut self) {
        self.shutdown.store(true, Ordering::Relaxed);
    }
}

async fn handle_client(mut client: TcpStream, resolver: DynamicDohResolver) -> Result<(), String> {
    let mut buf = Vec::with_capacity(1024);
    let mut chunk = [0u8; 1024];
    let header_end = loop {
        let n = client
            .read(&mut chunk)
            .await
            .map_err(|e| format!("gagal baca permintaan proxy: {e}"))?;
        if n == 0 {
            return Ok(());
        }
        buf.extend_from_slice(&chunk[..n]);
        if let Some(pos) = buf.windows(4).position(|w| w == b"\r\n\r\n") {
            break pos + 4;
        }
        if buf.len() > MAX_HEADER_BYTES {
            let _ = client
                .write_all(b"HTTP/1.1 431 Request Header Fields Too Large\r\n\r\n")
                .await;
            return Ok(());
        }
    };

    let head_str = String::from_utf8_lossy(&buf[..header_end]);
    let mut lines = head_str.split("\r\n");
    let request_line = lines.next().unwrap_or("");
    let mut parts = request_line.split_whitespace();
    let method = parts.next().unwrap_or("");
    let target = parts.next().unwrap_or("");
    let version = parts.next().unwrap_or("HTTP/1.1");

    if method.eq_ignore_ascii_case("CONNECT") {
        let Some((host, port)) = parse_host_port(target, 443) else {
            let _ = client.write_all(b"HTTP/1.1 400 Bad Request\r\n\r\n").await;
            return Ok(());
        };
        let mut upstream = match connect_via_doh(&resolver, &host, port).await {
            Ok(s) => s,
            Err(_) => {
                let _ = client.write_all(b"HTTP/1.1 502 Bad Gateway\r\n\r\n").await;
                return Ok(());
            }
        };
        client
            .write_all(b"HTTP/1.1 200 Connection Established\r\n\r\n")
            .await
            .map_err(|e| e.to_string())?;
        if buf.len() > header_end {
            upstream
                .write_all(&buf[header_end..])
                .await
                .map_err(|e| e.to_string())?;
        }
        let _ = tokio::io::copy_bidirectional(&mut client, &mut upstream).await;
        return Ok(());
    }

    // Plain HTTP proxy request: `GET http://host[:port]/path HTTP/1.1`
    let parsed = url::Url::parse(target).map_err(|e| e.to_string())?;
    let host = parsed.host_str().ok_or("host kosong")?.to_string();
    let port = parsed.port_or_known_default().unwrap_or(80);
    let mut upstream = match connect_via_doh(&resolver, &host, port).await {
        Ok(s) => s,
        Err(_) => {
            let _ = client.write_all(b"HTTP/1.1 502 Bad Gateway\r\n\r\n").await;
            return Ok(());
        }
    };

    let mut path = parsed.path().to_string();
    if let Some(q) = parsed.query() {
        path.push('?');
        path.push_str(q);
    }
    let mut rewritten = format!("{method} {path} {version}\r\n");
    for line in lines {
        if line.is_empty() {
            break;
        }
        if line.to_ascii_lowercase().starts_with("proxy-connection:") {
            continue;
        }
        rewritten.push_str(line);
        rewritten.push_str("\r\n");
    }
    rewritten.push_str("\r\n");

    upstream
        .write_all(rewritten.as_bytes())
        .await
        .map_err(|e| e.to_string())?;
    if buf.len() > header_end {
        upstream
            .write_all(&buf[header_end..])
            .await
            .map_err(|e| e.to_string())?;
    }
    let _ = tokio::io::copy_bidirectional(&mut client, &mut upstream).await;
    Ok(())
}

async fn connect_via_doh(
    resolver: &DynamicDohResolver,
    host: &str,
    port: u16,
) -> Result<TcpStream, String> {
    let ips = resolver.resolve_ips(host).await?;
    let mut last_err = String::from("tidak ada alamat tujuan");
    for ip in ips {
        let addr = SocketAddr::new(ip, port);
        match tokio::time::timeout(CONNECT_TIMEOUT, TcpStream::connect(addr)).await {
            Ok(Ok(stream)) => {
                let _ = stream.set_nodelay(true);
                return Ok(stream);
            }
            Ok(Err(e)) => last_err = e.to_string(),
            Err(_) => last_err = "koneksi timeout".to_string(),
        }
    }
    Err(last_err)
}

fn parse_host_port(raw: &str, default_port: u16) -> Option<(String, u16)> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    if let Some(rest) = trimmed.strip_prefix('[') {
        let end = rest.find(']')?;
        let host = rest[..end].to_string();
        let port = rest[end + 1..]
            .strip_prefix(':')
            .and_then(|p| p.parse::<u16>().ok())
            .unwrap_or(default_port);
        return Some((host, port));
    }
    match trimmed.rsplit_once(':') {
        Some((h, p)) if !h.is_empty() => Some((h.to_string(), p.parse::<u16>().ok()?)),
        _ => Some((trimmed.to_string(), default_port)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::doh::DnsConfig;
    use std::io::{Read, Write};
    use std::net::TcpListener as StdTcpListener;
    use std::net::TcpStream as StdTcpStream;

    #[test]
    fn tunnels_connect_and_plain_http_through_loopback_proxy() {
        let target = StdTcpListener::bind("127.0.0.1:0").expect("bind target");
        let target_port = target.local_addr().expect("addr").port();
        let target_thread = std::thread::spawn(move || {
            for _ in 0..2 {
                if let Ok((mut s, _)) = target.accept() {
                    let mut buf = [0u8; 512];
                    let _ = s.read(&mut buf);
                    let _ = s.write_all(
                        b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nOK",
                    );
                }
            }
        });

        let resolver = DynamicDohResolver::new(DnsConfig::System, None);
        let proxy = DohLoopbackProxy::start(resolver).expect("start proxy");

        // 1. Test CONNECT tunnel
        let mut c1 = StdTcpStream::connect(("127.0.0.1", proxy.port)).expect("connect proxy");
        let req1 = format!(
            "CONNECT 127.0.0.1:{target_port} HTTP/1.1\r\nHost: 127.0.0.1:{target_port}\r\n\r\n"
        );
        c1.write_all(req1.as_bytes()).expect("write connect");
        let mut resp1 = [0u8; 128];
        let n1 = c1.read(&mut resp1).expect("read connect resp");
        assert!(String::from_utf8_lossy(&resp1[..n1]).contains("200 Connection Established"));
        c1.write_all(b"GET /hello HTTP/1.1\r\nHost: localhost\r\n\r\n")
            .expect("write inner");
        let mut body1 = String::new();
        c1.read_to_string(&mut body1).expect("read inner");
        assert!(body1.ends_with("OK"));

        // 2. Test plain HTTP forward
        let mut c2 = StdTcpStream::connect(("127.0.0.1", proxy.port)).expect("connect proxy 2");
        let req2 = format!("GET http://127.0.0.1:{target_port}/plain HTTP/1.1\r\nHost: 127.0.0.1:{target_port}\r\nConnection: close\r\n\r\n");
        c2.write_all(req2.as_bytes()).expect("write http");
        let mut body2 = String::new();
        c2.read_to_string(&mut body2).expect("read http");
        assert!(body2.ends_with("OK"));

        let _ = target_thread.join();
    }
}
