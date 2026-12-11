pub mod client;
pub mod distribution;
pub mod mdns;
pub mod server;
pub mod tls;
pub mod types;

pub use client::{HubClient, HubStreamRelay};
pub use mdns::{detect_lan_ipv4, discover_hubs, MdnsAdvertiser};
pub use server::HubServer;
pub use types::{
    AppUpdateInfo, DiscoveredHub, HubError, HubExtensionCatalog, HubStatusResponse,
    PairedHubCredentials, PairingQrPayload, PeerInfo, RemoteDownloadRequest, RemoteFileInfo,
    ScheduleUpdateItem, SyncSummary,
};

#[cfg(test)]
mod tests {
    use std::io::{Read, Write};
    use std::net::TcpListener;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::Arc;
    use std::time::Duration;

    use lumen_db::Database;
    use lumen_download::{DownloadManager, SourceResolver};
    use lumen_model::{Episode, MediaKind, MediaRef, StreamKind, VideoSource};
    use lumen_net::NetClient;
    use lumen_sync::{record_change, HlcClock, ProgressPayload};
    use tempfile::TempDir;

    use super::*;

    struct StaticResolver(Vec<VideoSource>);
    impl SourceResolver for StaticResolver {
        fn resolve_sources(
            &self,
            _media: &MediaRef,
            _episode: &Episode,
        ) -> Result<Vec<VideoSource>, String> {
            Ok(self.0.clone())
        }
    }

    fn sample_media() -> MediaRef {
        MediaRef {
            source_id: "otakudesu".to_string(),
            id: "frieren".to_string(),
            kind: MediaKind::Anime,
            title: "Frieren".to_string(),
            cover_url: None,
            url: "https://otakudesu.blog/anime/frieren/".to_string(),
            duration: None,
        }
    }

    fn sample_ep() -> Episode {
        Episode {
            id: "ep-1".to_string(),
            number: 1.0,
            title: Some("Akhir Perjalanan".to_string()),
            released_at: None,
        }
    }

    fn serve_bytes(payload: Vec<u8>) -> (String, Arc<AtomicBool>) {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
        let port = listener.local_addr().expect("addr").port();
        listener.set_nonblocking(true).expect("nb");
        let stop = Arc::new(AtomicBool::new(false));
        let stop_bg = Arc::clone(&stop);
        std::thread::spawn(move || {
            while !stop_bg.load(Ordering::SeqCst) {
                match listener.accept() {
                    Ok((mut s, _)) => {
                        let data = payload.clone();
                        std::thread::spawn(move || {
                            let _ = s.set_nonblocking(false);
                            let mut buf = [0u8; 1024];
                            let _ = s.read(&mut buf);
                            let hdr = format!(
                                "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                                data.len()
                            );
                            let _ = s.write_all(hdr.as_bytes());
                            let _ = s.write_all(&data);
                        });
                    }
                    Err(ref e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                        std::thread::sleep(Duration::from_millis(10));
                    }
                    Err(_) => break,
                }
            }
        });
        (format!("http://127.0.0.1:{port}/video.mp4"), stop)
    }

    #[test]
    fn pairing_qr_rejects_unpaired_wrong_pin_and_reused_codes() {
        let tmp = TempDir::new().expect("tmp");
        let db = tmp.path().join("pc.db");
        let _ = Database::open(&db).expect("db");
        let dl = DownloadManager::new(
            db.clone(),
            tmp.path().join("dl"),
            NetClient::new().expect("net"),
            Arc::new(StaticResolver(vec![])),
        );
        let server = HubServer::start(
            "127.0.0.1:0",
            &tmp.path().join("hub"),
            db,
            "PC Rumah".to_string(),
            dl,
            Arc::new(HlcClock::new("pc-1")),
            false,
        )
        .expect("start hub");

        // 1. Unpaired device (bogus bearer token) MUST be rejected with Unauthorized (401)!
        let bad_client = HubClient::from_credentials(PairedHubCredentials {
            host: server.host.clone(),
            port: server.port,
            cert_sha256: server.cert_sha256.clone(),
            device_token: "forged-token".to_string(),
            pc_name: "PC Rumah".to_string(),
        })
        .expect("client");
        assert!(matches!(bad_client.status(), Err(HubError::Unauthorized)));

        // 2. Wrong certificate SHA-256 pin MUST fail TLS handshake!
        let mut wrong_pin_qr = server.generate_pairing_qr().expect("qr");
        wrong_pin_qr.cert_sha256 = "0".repeat(64);
        assert!(HubClient::pair_with_qr(&wrong_pin_qr, "hp-1", "HP Android").is_err());

        // 3. Valid QR pairing succeeds!
        let qr = server.generate_pairing_qr().expect("qr");
        let creds = HubClient::pair_with_qr(&qr, "hp-1", "HP Android").expect("pair ok");
        assert_eq!(creds.pc_name, "PC Rumah");

        // 4. Reusing the exact same one-time pairing code fails!
        assert!(matches!(
            HubClient::pair_with_qr(&qr, "hp-2", "HP Lain"),
            Err(HubError::InvalidPairingCode)
        ));

        // 5. Paired device accesses /v1/status cleanly!
        let paired = HubClient::from_credentials(creds).expect("paired client");
        let st = paired.status().expect("status");
        assert_eq!(st.pc_name, "PC Rumah");
        assert_eq!(st.peer_count, 1);

        // 5b. Renaming peer updates its stored name cleanly.
        server
            .rename_peer("hp-1", "Infinix Kamar")
            .expect("rename peer");
        let peers = server.list_peers().expect("peers");
        assert_eq!(peers.len(), 1);
        assert_eq!(peers[0].name, "Infinix Kamar");

        // 6. Forgetting peer revokes its token immediately!
        server.forget_peer("hp-1").expect("forget");
        assert!(matches!(paired.status(), Err(HubError::Unauthorized)));
    }

    #[test]
    fn remote_download_range_streaming_waiting_pc_and_sync_end_to_end() {
        let tmp = TempDir::new().expect("tmp");
        let pc_db = tmp.path().join("pc.db");
        let hp_db = tmp.path().join("hp.db");
        let _ = Database::open(&pc_db).expect("pc db");
        let _ = Database::open(&hp_db).expect("hp db");

        let video_bytes: Vec<u8> = (0..131_072).map(|i| ((i * 13) % 251) as u8).collect();
        let (video_url, stop_http) = serve_bytes(video_bytes.clone());

        let pc_dl = DownloadManager::new(
            pc_db.clone(),
            tmp.path().join("pc_dl"),
            NetClient::new().expect("net"),
            Arc::new(StaticResolver(vec![VideoSource {
                url: video_url,
                kind: StreamKind::Mp4,
                quality: Some("720p".to_string()),
                server: "local".to_string(),
                headers: vec![],
                subtitles: vec![],
            }])),
        );
        let hp_dl = DownloadManager::new(
            hp_db.clone(),
            tmp.path().join("hp_dl"),
            NetClient::new().expect("net"),
            Arc::new(StaticResolver(vec![])),
        );

        let media = sample_media();
        let ep = sample_ep();

        // While away from LAN (PC Hub not connected yet): HP adds to Library and queues `waiting_pc`.
        {
            let db = Database::open(&hp_db).expect("db");
            db.connection()
                .execute(
                    "INSERT INTO media (source_id, remote_id, kind, title, url, updated_at)
                     VALUES (?1, ?2, 'anime', ?3, ?4, 1000)",
                    rusqlite::params![media.source_id, media.id, media.title, media.url],
                )
                .expect("m");
            let mid = db.connection().last_insert_rowid();
            db.connection()
                .execute(
                    "INSERT INTO library_entry (media_id, added_at) VALUES (?1, 1000)",
                    [mid],
                )
                .expect("le");
        }
        let queued_away = hp_dl
            .enqueue_waiting_pc(&media, &ep, Some("720p"), None)
            .expect("waiting_pc");
        assert_eq!(queued_away.state, "waiting_pc");
        assert_eq!(hp_dl.list_waiting_pc().expect("list").len(), 1);

        // PC comes online on the same LAN -> pair & flush waiting_pc automatically!
        let pc_clock = Arc::new(HlcClock::new("pc-1"));
        let hp_clock = HlcClock::new("hp-1");
        let server = HubServer::start(
            "127.0.0.1:0",
            &tmp.path().join("hub"),
            pc_db.clone(),
            "PC Studio".to_string(),
            pc_dl,
            pc_clock,
            false,
        )
        .expect("start");
        let qr = server.generate_pairing_qr().expect("qr");
        let creds = HubClient::pair_with_qr(&qr, "hp-1", "HP Pixel").expect("pair");
        let client = HubClient::from_credentials(creds).expect("client");

        let flushed = client.flush_waiting_pc_downloads(&hp_dl).expect("flush");
        assert_eq!(flushed, 1);
        assert!(hp_dl.list_waiting_pc().expect("list empty").is_empty());

        // Wait for PC to finish downloading the episode requested by HP!
        let mut remote_file = None;
        for _ in 0..120 {
            let files = client.list_files().expect("files");
            if let Some(f) = files.into_iter().find(|f| f.episode_id == "ep-1") {
                remote_file = Some(f);
                break;
            }
            std::thread::sleep(Duration::from_millis(25));
        }
        stop_http.store(true, Ordering::SeqCst);
        let rf = remote_file.expect("PC finished remote download");
        assert_eq!(rf.size_bytes, video_bytes.len() as u64);

        // Stream via HTTP 206 Range over pinned TLS directly AND through HubStreamRelay!
        let (status, _ct, cr, slice) = client
            .fetch_file_range(rf.download_id, &rf.entry_file, Some("bytes=1024-4095"))
            .expect("range fetch");
        assert_eq!(status, 206);
        assert_eq!(cr.as_deref(), Some("bytes 1024-4095/131072"));
        assert_eq!(slice, &video_bytes[1024..=4095]);

        let relay = HubStreamRelay::start(client.clone()).expect("relay");
        let relay_url = relay.url_for(rf.download_id, &rf.entry_file);
        let plain_http = reqwest::blocking::Client::builder()
            .no_proxy()
            .build()
            .expect("http");
        let rresp = plain_http
            .get(&relay_url)
            .header(reqwest::header::RANGE, "bytes=50000-51023")
            .send()
            .expect("relay get");
        assert_eq!(rresp.status().as_u16(), 206);
        assert_eq!(
            rresp.bytes().expect("b").as_ref(),
            &video_bytes[50000..=51023]
        );

        // Bidirectional sync over pinned TLS: HP records progress -> synced to PC!
        let prog = ProgressPayload {
            media: media.clone(),
            episode: ep.clone(),
            position_ms: 420_000,
            duration_ms: 1_440_000,
            completed: false,
            updated_at: 1_700_000_050_000,
        };
        record_change(
            &hp_db,
            "progress",
            "otakudesu:frieren:ep-1",
            &prog,
            &hp_clock,
            1_700_000_050_000,
        )
        .expect("rec");

        let (summary, _cursor) = client
            .sync_bidirectional(&hp_db, &hp_clock, 1_700_000_060_000, None)
            .expect("sync");
        assert_eq!(summary.pushed, 1);

        let pc_pos: i64 = Database::open(&pc_db)
            .expect("pc")
            .connection()
            .query_row("SELECT position_ms FROM progress LIMIT 1", [], |r| r.get(0))
            .expect("pc pos");
        assert_eq!(pc_pos, 420_000);
    }

    #[test]
    fn serves_extensions_and_android_apk_update_over_pinned_hub() {
        let tmp = TempDir::new().expect("tmp");
        let pc_db = tmp.path().join("pc.db");
        let dist_dir = tmp.path().join("dist");
        let repo_dir = dist_dir.join("repo");
        std::fs::create_dir_all(&repo_dir).expect("mkdir repo");

        let fake_wasm = b"\x00asm\x01\x00\x00\x00test-wasm-payload".to_vec();
        let wasm_path = repo_dir.join("demo.wasm");
        std::fs::write(&wasm_path, &fake_wasm).expect("write wasm");
        let index_json = serde_json::json!({
            "name": "Lumen PC Repo",
            "public_key": "aa".repeat(32),
            "extensions": [{
                "id": "demo",
                "name": "Demo Source",
                "version": "0.2.0",
                "abi_version": 1,
                "kinds": ["anime"],
                "icon_url": "https://example.test/icon.png",
                "url_wasm": url::Url::from_file_path(&wasm_path).expect("url").to_string(),
                "sha256": "bb".repeat(32),
                "signature": "cc".repeat(64)
            }]
        });
        std::fs::write(
            repo_dir.join("index.json"),
            serde_json::to_vec_pretty(&index_json).expect("json"),
        )
        .expect("write index");

        let fake_apk = vec![0x50u8, 0x4b, 0x03, 0x04, 0x11, 0x22, 0x33, 0x44];
        std::fs::write(
            dist_dir.join("Lumen-0.1.1-android-arm64-v8a.apk"),
            &fake_apk,
        )
        .expect("write apk");
        let sidecar = serde_json::json!({
            "version_name": "0.1.1",
            "version_code": 2002,
            "abis": {
                "arm64-v8a": {
                    "filename": "Lumen-0.1.1-android-arm64-v8a.apk",
                    "version_code": 2002
                }
            }
        });
        std::fs::write(
            dist_dir.join("android-update.json"),
            serde_json::to_vec_pretty(&sidecar).expect("sidecar"),
        )
        .expect("write sidecar");

        {
            let db = Database::open(&pc_db).expect("db");
            let repo_val =
                serde_json::to_string(&repo_dir.to_string_lossy().to_string()).expect("s");
            let dist_val =
                serde_json::to_string(&dist_dir.to_string_lossy().to_string()).expect("s");
            db.connection()
                .execute(
                    "INSERT INTO setting (key, value_json) VALUES ('hub_repo_dir', ?1), ('hub_release_dir', ?2)",
                    rusqlite::params![repo_val, dist_val],
                )
                .expect("settings");
        }

        let pc_dl = DownloadManager::new(
            pc_db.clone(),
            tmp.path().join("pc_dl"),
            NetClient::new().expect("net"),
            Arc::new(StaticResolver(vec![])),
        );
        let server = HubServer::start(
            "127.0.0.1:0",
            &tmp.path().join("hub"),
            pc_db,
            "PC Rumah".to_string(),
            pc_dl,
            Arc::new(HlcClock::new("pc-1")),
            false,
        )
        .expect("start hub");

        // Unauthenticated client MUST be rejected on both extension and APK routes.
        let unauth = HubClient::from_credentials(PairedHubCredentials {
            host: server.host.clone(),
            port: server.port,
            cert_sha256: server.cert_sha256.clone(),
            device_token: "invalid".to_string(),
            pc_name: "PC Rumah".to_string(),
        })
        .expect("unauth");
        assert!(matches!(
            unauth.extensions_index(),
            Err(HubError::Unauthorized)
        ));
        assert!(matches!(
            unauth.check_app_update("arm64-v8a"),
            Err(HubError::Unauthorized)
        ));

        let qr = server.generate_pairing_qr().expect("qr");
        let creds = HubClient::pair_with_qr(&qr, "hp-1", "Infinix").expect("pair");
        let client = HubClient::from_credentials(creds).expect("client");

        // Paired phone fetches PC extension catalog + signed WASM bytes.
        let catalog = client
            .extensions_index()
            .expect("index")
            .expect("has catalog");
        assert_eq!(catalog.repo_name, "Lumen PC Repo");
        assert_eq!(catalog.extensions.len(), 1);
        assert_eq!(catalog.extensions[0].id, "demo");
        assert_eq!(catalog.extensions[0].url_wasm, "hub-wasm://demo");
        let wasm = client.download_extension_wasm("demo").expect("wasm");
        assert_eq!(wasm, fake_wasm);

        // Paired phone checks Android update metadata and downloads APK with SHA-256 check.
        let update = client
            .check_app_update("arm64-v8a")
            .expect("check update")
            .expect("has update");
        assert_eq!(update.version_name, "0.1.1");
        assert_eq!(update.version_code, 2002);
        assert_eq!(update.size_bytes, fake_apk.len() as u64);

        let dest = tmp.path().join("dl/update.apk");
        assert!(client
            .download_app_apk("arm64-v8a", &dest, Some(&"0".repeat(64)))
            .is_err());
        assert!(!dest.exists());

        let downloaded_sha = client
            .download_app_apk("arm64-v8a", &dest, Some(&update.sha256))
            .expect("download apk");
        assert_eq!(downloaded_sha, update.sha256);
        assert_eq!(std::fs::read(&dest).expect("read apk"), fake_apk);
    }

    #[test]
    fn remote_download_pause_resume_cancel_over_hub() {
        let tmp = TempDir::new().expect("tmp");
        let pc_db = tmp.path().join("pc.db");
        let pc_dl = DownloadManager::new(
            pc_db.clone(),
            tmp.path().join("pc_dl"),
            NetClient::new().expect("net"),
            Arc::new(StaticResolver(vec![])),
        );
        let server = HubServer::start(
            "127.0.0.1:0",
            &tmp.path().join("hub"),
            pc_db.clone(),
            "PC Rumah".to_string(),
            pc_dl,
            Arc::new(HlcClock::new("pc-1")),
            false,
        )
        .expect("start hub");

        let qr = server.generate_pairing_qr().expect("qr");
        let creds = HubClient::pair_with_qr(&qr, "hp-1", "HP").expect("pair");
        let client = HubClient::from_credentials(creds).expect("client");

        // Enqueue a download on PC (empty resolver -> transitions to failed quickly).
        let req = RemoteDownloadRequest {
            media: MediaRef {
                source_id: "rule34video".to_string(),
                id: "vid-1".to_string(),
                kind: MediaKind::Video,
                title: "Sample Video".to_string(),
                cover_url: None,
                url: "https://example.test/vid-1".to_string(),
                duration: None,
            },
            episode: Episode {
                id: "vid-1".to_string(),
                number: 1.0,
                title: Some("Sample Video".to_string()),
                released_at: None,
            },
            quality: Some("1080p".to_string()),
            server: Some("default".to_string()),
        };
        let item = client.request_download(&req).expect("request download");

        // Wait briefly for the empty resolver to mark it failed, then test remote resume (exact mobile bug!).
        for _ in 0..30 {
            let list = client.list_downloads().expect("list");
            if list.iter().any(|d| d.id == item.id && d.state == "failed") {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(20));
        }

        // Resume failed download remotely via PC Hub (clears error and re-dispatches).
        client
            .resume_download(item.id)
            .expect("remote resume failed");
        for _ in 0..30 {
            let list = client.list_downloads().expect("list after re-dispatch");
            if list.iter().any(|d| d.id == item.id && d.state == "failed") {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(20));
        }

        // Mark queued in PC DB to deterministically test remote pause -> paused -> resume -> cancel.
        {
            let db = Database::open(&pc_db).expect("db");
            db.connection()
                .execute(
                    "UPDATE download SET state = 'queued' WHERE id = ?1",
                    [item.id],
                )
                .expect("force queued");
        }
        client.pause_download(item.id).expect("remote pause");
        let after_pause = client.list_downloads().expect("list after pause");
        assert!(after_pause
            .iter()
            .any(|d| d.id == item.id && d.state == "paused"));

        client
            .resume_download(item.id)
            .expect("remote resume paused");
        let after_resume = client.list_downloads().expect("list after resume");
        assert!(after_resume.iter().any(|d| d.id == item.id));

        client.cancel_download(item.id).expect("remote cancel");
        let after_cancel = client.list_downloads().expect("list after cancel");
        assert!(after_cancel.is_empty());
    }
}
