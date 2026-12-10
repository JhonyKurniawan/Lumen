use std::collections::HashMap;
use std::time::{Duration, Instant};

use mdns_sd::{ServiceDaemon, ServiceEvent, ServiceInfo};

use crate::types::DiscoveredHub;

pub const SERVICE_TYPE: &str = "_lumen._tcp.local.";

pub struct MdnsAdvertiser {
    daemon: ServiceDaemon,
    fullname: String,
}

impl MdnsAdvertiser {
    pub fn start(pc_name: &str, host_ip: &str, port: u16, cert_sha256: &str) -> Option<Self> {
        let daemon = ServiceDaemon::new().ok()?;
        let instance = pc_name
            .chars()
            .filter(|c| c.is_ascii_alphanumeric() || *c == '-' || *c == '_' || *c == ' ')
            .collect::<String>();
        let clean_name = if instance.trim().is_empty() {
            "Lumen-PC".to_string()
        } else {
            instance.trim().to_string()
        };
        let host_label = format!(
            "{}.local.",
            clean_name.replace(' ', "-").to_ascii_lowercase()
        );
        let mut props = HashMap::new();
        props.insert("name".to_string(), pc_name.to_string());
        props.insert("cert_sha256".to_string(), cert_sha256.to_string());
        props.insert("version".to_string(), env!("CARGO_PKG_VERSION").to_string());

        let info = ServiceInfo::new(
            SERVICE_TYPE,
            &clean_name,
            &host_label,
            host_ip,
            port,
            Some(props),
        )
        .ok()?;
        let fullname = info.get_fullname().to_string();
        daemon.register(info).ok()?;
        Some(Self { daemon, fullname })
    }
}

impl Drop for MdnsAdvertiser {
    fn drop(&mut self) {
        let _ = self.daemon.unregister(&self.fullname);
        let _ = self.daemon.shutdown();
    }
}

pub fn discover_hubs(timeout: Duration) -> Vec<DiscoveredHub> {
    let Ok(daemon) = ServiceDaemon::new() else {
        return Vec::new();
    };
    let Ok(receiver) = daemon.browse(SERVICE_TYPE) else {
        let _ = daemon.shutdown();
        return Vec::new();
    };
    let deadline = Instant::now() + timeout;
    let mut found: HashMap<String, DiscoveredHub> = HashMap::new();
    while Instant::now() < deadline {
        let rem = deadline.saturating_duration_since(Instant::now());
        let step = rem.min(Duration::from_millis(120));
        match receiver.recv_timeout(step) {
            Ok(ServiceEvent::ServiceResolved(info)) => {
                let ip = info
                    .get_addresses_v4()
                    .into_iter()
                    .next()
                    .map(|a| a.to_string())
                    .or_else(|| info.get_addresses().iter().next().map(ToString::to_string));
                let Some(host) = ip else {
                    continue;
                };
                let cert = info
                    .get_property_val_str("cert_sha256")
                    .unwrap_or_default()
                    .to_string();
                let name = info
                    .get_property_val_str("name")
                    .unwrap_or_else(|| info.get_fullname())
                    .to_string();
                let key = format!("{host}:{}", info.get_port());
                found.insert(
                    key,
                    DiscoveredHub {
                        pc_name: name,
                        host,
                        port: info.get_port(),
                        cert_sha256: cert,
                    },
                );
            }
            Ok(_) => {}
            Err(_) => break,
        }
    }
    let _ = daemon.shutdown();
    found.into_values().collect()
}

/// Detects the primary outbound LAN IPv4 address without sending network traffic.
pub fn detect_lan_ipv4() -> String {
    if let Ok(sock) = std::net::UdpSocket::bind("0.0.0.0:0") {
        if sock.connect("8.8.8.8:80").is_ok() {
            if let Ok(addr) = sock.local_addr() {
                if let std::net::IpAddr::V4(v4) = addr.ip() {
                    if !v4.is_loopback() {
                        return v4.to_string();
                    }
                }
            }
        }
    }
    "127.0.0.1".to_string()
}
