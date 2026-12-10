pub mod auto_delete;
pub mod error;
pub mod hls;
pub mod manager;
pub mod mp4;
pub mod path;
pub mod relocate;

pub use auto_delete::{remove_download_artifact, run_auto_delete, Clock, FakeClock, SystemClock};
pub use error::DownloadError;
pub use manager::{DownloadItem, DownloadManager, SourceResolver};
pub use path::{default_download_dir, episode_output_dir, sanitize_segment};
pub use relocate::{relocate_downloads, RelocateSummary};

#[cfg(test)]
mod tests {
    use std::collections::HashMap;
    use std::io::{Read, Write};
    use std::net::TcpListener;
    use std::path::PathBuf;
    use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
    use std::sync::Arc;
    use std::time::Duration;

    use aes::cipher::block_padding::Pkcs7;
    use aes::cipher::{BlockEncryptMut, KeyIvInit};
    use lumen_db::Database;
    use lumen_model::{Episode, MediaKind, MediaRef, StreamKind, Subtitle, VideoSource};
    use lumen_net::NetClient;
    use tempfile::TempDir;

    use super::*;

    type Aes128CbcEnc = cbc::Encryptor<aes::Aes128>;

    struct StaticResolver {
        sources: Vec<VideoSource>,
    }

    impl SourceResolver for StaticResolver {
        fn resolve_sources(
            &self,
            _media: &MediaRef,
            _episode: &Episode,
        ) -> Result<Vec<VideoSource>, String> {
            Ok(self.sources.clone())
        }
    }

    fn seed_library_media(db_path: &std::path::Path, media: &MediaRef) -> i64 {
        let db = Database::open(db_path).expect("db");
        db.connection()
            .execute(
                "INSERT INTO media (source_id, remote_id, kind, title, url, updated_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, 1000)",
                rusqlite::params![
                    media.source_id,
                    media.id,
                    media.kind.as_str(),
                    media.title,
                    media.url
                ],
            )
            .expect("media");
        let mid = db.connection().last_insert_rowid();
        db.connection()
            .execute(
                "INSERT INTO library_entry (media_id, added_at) VALUES (?1, 1000)",
                [mid],
            )
            .expect("lib entry");
        mid
    }

    fn sample_media() -> MediaRef {
        MediaRef {
            source_id: "otakudesu".to_string(),
            id: "sayonara-lara".to_string(),
            kind: MediaKind::Anime,
            title: "Sayonara Lara".to_string(),
            cover_url: None,
            url: "https://otakudesu.blog/anime/sayonara-lara/".to_string(),
            duration: None,
        }
    }

    fn sample_ep(id: &str, num: f32) -> Episode {
        Episode {
            id: id.to_string(),
            number: num,
            title: Some(format!("Episode {}", num as i32)),
            released_at: None,
        }
    }

    fn start_test_http_server(
        routes: HashMap<String, Vec<u8>>,
        throttle_chunk_ms: u64,
    ) -> (String, Arc<AtomicUsize>, Arc<AtomicBool>) {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
        let addr = listener.local_addr().expect("addr");
        listener.set_nonblocking(true).expect("nonblocking");
        let range_hits = Arc::new(AtomicUsize::new(0));
        let stop = Arc::new(AtomicBool::new(false));
        let range_hits_bg = Arc::clone(&range_hits);
        let stop_bg = Arc::clone(&stop);

        std::thread::spawn(move || {
            while !stop_bg.load(Ordering::SeqCst) {
                match listener.accept() {
                    Ok((mut stream, _)) => {
                        let routes_c = routes.clone();
                        let rh = Arc::clone(&range_hits_bg);
                        std::thread::spawn(move || {
                            let _ = stream.set_nonblocking(false);
                            let mut buf = [0u8; 4096];
                            let Ok(n) = stream.read(&mut buf) else {
                                return;
                            };
                            let req = String::from_utf8_lossy(&buf[..n]);
                            let path = req
                                .lines()
                                .next()
                                .and_then(|l| l.split_whitespace().nth(1))
                                .unwrap_or("/");
                            let range_start: Option<usize> = req.lines().find_map(|line| {
                                let lower = line.to_ascii_lowercase();
                                lower
                                    .strip_prefix("range: bytes=")
                                    .and_then(|rest| rest.split('-').next())
                                    .and_then(|s| s.trim().parse::<usize>().ok())
                            });

                            let Some(body) = routes_c.get(path) else {
                                let _ = stream.write_all(
                                    b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n",
                                );
                                return;
                            };

                            if let Some(start) = range_start {
                                rh.fetch_add(1, Ordering::SeqCst);
                                if start >= body.len() {
                                    let resp = format!(
                                        "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */{}\r\nContent-Length: 0\r\n\r\n",
                                        body.len()
                                    );
                                    let _ = stream.write_all(resp.as_bytes());
                                    return;
                                }
                                let slice = &body[start..];
                                let header = format!(
                                    "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes {}-{}/{}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                                    start,
                                    body.len() - 1,
                                    body.len(),
                                    slice.len()
                                );
                                let _ = stream.write_all(header.as_bytes());
                                for chunk in slice.chunks(32 * 1024) {
                                    if stream.write_all(chunk).is_err() {
                                        break;
                                    }
                                    if throttle_chunk_ms > 0 {
                                        std::thread::sleep(Duration::from_millis(
                                            throttle_chunk_ms,
                                        ));
                                    }
                                }
                            } else {
                                let header = format!(
                                    "HTTP/1.1 200 OK\r\nAccept-Ranges: bytes\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                                    body.len()
                                );
                                let _ = stream.write_all(header.as_bytes());
                                for chunk in body.chunks(32 * 1024) {
                                    if stream.write_all(chunk).is_err() {
                                        break;
                                    }
                                    if throttle_chunk_ms > 0 {
                                        std::thread::sleep(Duration::from_millis(
                                            throttle_chunk_ms,
                                        ));
                                    }
                                }
                            }
                        });
                    }
                    Err(ref e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                        std::thread::sleep(Duration::from_millis(10));
                    }
                    Err(_) => break,
                }
            }
        });

        (
            format!("http://127.0.0.1:{}", addr.port()),
            range_hits,
            stop,
        )
    }

    fn wait_for_state(mgr: &DownloadManager, id: i64, target: &str) -> DownloadItem {
        for _ in 0..200 {
            let items = mgr.list_downloads(None).expect("list");
            if let Some(found) = items.into_iter().find(|i| i.id == id) {
                if found.state == target {
                    return found;
                }
                if found.state == "failed" && target != "failed" {
                    panic!("download failed unexpectedly: {:?}", found.error);
                }
            }
            std::thread::sleep(Duration::from_millis(25));
        }
        panic!("timed out waiting for download #{id} to reach state {target}");
    }

    #[test]
    fn enforces_library_gate_and_creates_no_download_row() {
        let tmp = TempDir::new().expect("tmp");
        let db_path = tmp.path().join("lumen.db");
        let _ = Database::open(&db_path).expect("db");

        let mgr = DownloadManager::new(
            db_path.clone(),
            tmp.path().join("downloads"),
            NetClient::new().expect("net"),
            Arc::new(StaticResolver { sources: vec![] }),
        );

        let err = mgr
            .enqueue(&sample_media(), &sample_ep("ep-1", 1.0), None, None)
            .expect_err("must reject media not in library");
        assert!(matches!(err, DownloadError::LibraryRequired));
        assert!(mgr.list_downloads(None).expect("list").is_empty());
    }

    #[test]
    fn mp4_download_resumes_from_partial_file_after_app_restart() {
        let tmp = TempDir::new().expect("tmp");
        let db_path = tmp.path().join("lumen.db");
        let dl_dir = tmp.path().join("downloads");
        let media = sample_media();
        seed_library_media(&db_path, &media);

        let payload: Vec<u8> = (0..(512 * 1024)).map(|i| (i % 251) as u8).collect();
        let subtitle_vtt = b"WEBVTT\n\n00:00:01.000 --> 00:00:03.000\nHalo dunia\n".to_vec();
        let mut routes = HashMap::new();
        routes.insert("/ep1.mp4".to_string(), payload.clone());
        routes.insert("/id.vtt".to_string(), subtitle_vtt.clone());
        let (base_url, range_hits, stop) = start_test_http_server(routes, 30);

        let resolver = Arc::new(StaticResolver {
            sources: vec![VideoSource {
                url: format!("{base_url}/ep1.mp4"),
                kind: StreamKind::Mp4,
                quality: Some("720p".to_string()),
                server: "local-test".to_string(),
                headers: vec![],
                subtitles: vec![Subtitle {
                    url: format!("{base_url}/id.vtt"),
                    lang: "id".to_string(),
                    label: "Indonesia".to_string(),
                    format: "vtt".to_string(),
                }],
            }],
        });

        // Session 1: start download, wait for partial progress (> 0 bytes), then simulate app closing!
        let mgr1 = DownloadManager::new(
            db_path.clone(),
            dl_dir.clone(),
            NetClient::new().expect("net"),
            Arc::clone(&resolver) as Arc<dyn SourceResolver>,
        );
        let item = mgr1
            .enqueue(&media, &sample_ep("ep-1", 1.0), Some("720p"), None)
            .expect("enqueue");

        let mut saw_partial = false;
        for _ in 0..80 {
            let list = mgr1.list_downloads(Some(MediaKind::Anime)).expect("list");
            if let Some(cur) = list.first() {
                if cur.bytes_done > 0 && cur.bytes_done < payload.len() as i64 {
                    saw_partial = true;
                    break;
                }
            }
            std::thread::sleep(Duration::from_millis(20));
        }
        assert!(saw_partial, "expected partial progress before interruption");
        mgr1.shutdown();
        std::thread::sleep(Duration::from_millis(80));

        // Session 2: reopen app with a fresh DownloadManager -> resumes via Range header!
        let mgr2 = DownloadManager::new(
            db_path.clone(),
            dl_dir,
            NetClient::new().expect("net"),
            resolver,
        );
        let resumed_count = mgr2.resume_incomplete().expect("resume incomplete");
        assert_eq!(resumed_count, 1);

        let done = wait_for_state(&mgr2, item.id, "done");
        stop.store(true, Ordering::SeqCst);

        assert!(
            range_hits.load(Ordering::SeqCst) >= 1,
            "expected HTTP Range resume request after restart"
        );
        let file_path = PathBuf::from(done.path.expect("done path"));
        assert_eq!(std::fs::read(&file_path).expect("read mp4"), payload);
        let sub_path = file_path.parent().expect("parent").join("sub_0_id.vtt");
        assert_eq!(std::fs::read(&sub_path).expect("read vtt"), subtitle_vtt);
        assert!(mgr2
            .has_downloaded_files(&media.source_id, &media.id)
            .expect("has files"));
    }

    #[test]
    fn downloads_hls_with_aes128_encryption_to_local_playlist() {
        let tmp = TempDir::new().expect("tmp");
        let db_path = tmp.path().join("lumen.db");
        let dl_dir = tmp.path().join("downloads");
        let media = sample_media();
        seed_library_media(&db_path, &media);

        let key = [0x11u8; 16];
        let mut routes = HashMap::new();
        routes.insert("/key.bin".to_string(), key.to_vec());
        routes.insert(
            "/master.m3u8".to_string(),
            b"#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1200000,RESOLUTION=1280x720\n720p.m3u8\n"
                .to_vec(),
        );
        routes.insert(
            "/720p.m3u8".to_string(),
            b"#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:6\n#EXT-X-MEDIA-SEQUENCE:0\n#EXT-X-KEY:METHOD=AES-128,URI=\"key.bin\"\n#EXTINF:5.0,\nseg0.ts\n#EXTINF:5.0,\nseg1.ts\n#EXT-X-ENDLIST\n"
                .to_vec(),
        );

        let plain0 = b"SEGMENT-ZERO-DATA-FOR-LUMEN-HLS-TEST".to_vec();
        let plain1 = b"SEGMENT-ONE-DATA-FOR-LUMEN-HLS-TEST!".to_vec();
        let iv0 = 0u128.to_be_bytes();
        let iv1 = 1u128.to_be_bytes();
        let enc0 = Aes128CbcEnc::new_from_slices(&key, &iv0)
            .expect("enc0")
            .encrypt_padded_vec_mut::<Pkcs7>(&plain0);
        let enc1 = Aes128CbcEnc::new_from_slices(&key, &iv1)
            .expect("enc1")
            .encrypt_padded_vec_mut::<Pkcs7>(&plain1);
        routes.insert("/seg0.ts".to_string(), enc0);
        routes.insert("/seg1.ts".to_string(), enc1);

        let (base_url, _, stop) = start_test_http_server(routes, 0);

        let mgr = DownloadManager::new(
            db_path,
            dl_dir,
            NetClient::new().expect("net"),
            Arc::new(StaticResolver {
                sources: vec![VideoSource {
                    url: format!("{base_url}/master.m3u8"),
                    kind: StreamKind::Hls,
                    quality: Some("720p".to_string()),
                    server: "vidhide".to_string(),
                    headers: vec![],
                    subtitles: vec![],
                }],
            }),
        );

        let item = mgr
            .enqueue(&media, &sample_ep("ep-hls", 2.0), Some("720p"), None)
            .expect("enqueue hls");
        let done = wait_for_state(&mgr, item.id, "done");
        stop.store(true, Ordering::SeqCst);

        let index_path = PathBuf::from(done.path.expect("index path"));
        assert!(index_path.ends_with("index.m3u8"));
        let playlist = std::fs::read_to_string(&index_path).expect("playlist");
        assert!(playlist.contains("seg_00000.ts"));
        assert!(playlist.contains("seg_00001.ts"));
        assert!(!playlist.contains("EXT-X-KEY"));

        let dir = index_path.parent().expect("dir");
        assert_eq!(std::fs::read(dir.join("seg_00000.ts")).expect("s0"), plain0);
        assert_eq!(std::fs::read(dir.join("seg_00001.ts")).expect("s1"), plain1);
    }

    #[test]
    fn auto_delete_uses_fake_clock_and_removes_only_old_completed_files() {
        let tmp = TempDir::new().expect("tmp");
        let db_path = tmp.path().join("lumen.db");
        let media = sample_media();
        let mid = seed_library_media(&db_path, &media);

        let day0_ms = 1_700_000_000_000i64;
        let clock = FakeClock::new(day0_ms);

        let db = Database::open(&db_path).expect("db");
        // Seed 3 episodes:
        // ep1: completed at day 0 (should be deleted after +7 days)
        // ep2: completed at day 5 (only 2 days old at day 7 -> must stay!)
        // ep3: NOT completed (progress 50% at day 0 -> must stay!)
        let mut ep_ids = Vec::new();
        for (i, rid) in ["ep-old", "ep-recent", "ep-unwatched"].iter().enumerate() {
            db.connection()
                .execute(
                    "INSERT INTO episode (media_id, remote_id, number) VALUES (?1, ?2, ?3)",
                    rusqlite::params![mid, rid, (i + 1) as f64],
                )
                .expect("ep");
            ep_ids.push(db.connection().last_insert_rowid());
        }

        let dir_old = tmp.path().join("old");
        let dir_recent = tmp.path().join("recent");
        let dir_unwatched = tmp.path().join("unwatched");
        std::fs::create_dir_all(&dir_old).expect("dir");
        std::fs::create_dir_all(&dir_recent).expect("dir");
        std::fs::create_dir_all(&dir_unwatched).expect("dir");
        let file_old = dir_old.join("video.mp4");
        let file_recent = dir_recent.join("video.mp4");
        let file_unwatched = dir_unwatched.join("video.mp4");
        std::fs::write(&file_old, b"old").expect("w");
        std::fs::write(&file_recent, b"recent").expect("w");
        std::fs::write(&file_unwatched, b"unwatched").expect("w");

        for (ep_id, file) in [
            (ep_ids[0], &file_old),
            (ep_ids[1], &file_recent),
            (ep_ids[2], &file_unwatched),
        ] {
            db.connection()
                .execute(
                    "INSERT INTO download (episode_id, location, state, path, created_at, finished_at)
                     VALUES (?1, 'pc', 'done', ?2, ?3, ?3)",
                    rusqlite::params![ep_id, file.to_string_lossy().to_string(), day0_ms],
                )
                .expect("dl");
        }

        let day5_ms = day0_ms + 5 * 86_400_000;
        db.connection()
            .execute(
                "INSERT INTO progress (episode_id, position_ms, duration_ms, completed, updated_at)
                 VALUES (?1, 1400000, 1440000, 1, ?2)",
                rusqlite::params![ep_ids[0], day0_ms],
            )
            .expect("p0");
        db.connection()
            .execute(
                "INSERT INTO progress (episode_id, position_ms, duration_ms, completed, updated_at)
                 VALUES (?1, 1400000, 1440000, 1, ?2)",
                rusqlite::params![ep_ids[1], day5_ms],
            )
            .expect("p1");
        db.connection()
            .execute(
                "INSERT INTO progress (episode_id, position_ms, duration_ms, completed, updated_at)
                 VALUES (?1, 500000, 1440000, 0, ?2)",
                rusqlite::params![ep_ids[2], day0_ms],
            )
            .expect("p2");
        drop(db);

        // At day 6: nothing should be deleted yet (retention = 7 days).
        clock.advance_days(6);
        assert_eq!(run_auto_delete(&db_path, 7, &clock).expect("day6"), 0);
        assert!(file_old.exists());

        // Advance +1 more day (day 7): only ep-old is deleted!
        clock.advance_days(1);
        assert_eq!(run_auto_delete(&db_path, 7, &clock).expect("day7"), 1);
        assert!(!file_old.exists());
        assert!(file_recent.exists());
        assert!(file_unwatched.exists());

        // Advance +5 more days (day 12): ep-recent is now 7 days old -> deleted; ep-unwatched STILL kept!
        clock.advance_days(5);
        assert_eq!(run_auto_delete(&db_path, 7, &clock).expect("day12"), 1);
        assert!(!file_recent.exists());
        assert!(file_unwatched.exists());
    }

    #[test]
    fn relocate_downloads_moves_mp4_hls_subtitles_and_updates_db() {
        let tmp = TempDir::new().expect("tmp");
        let db_path = tmp.path().join("lumen.db");
        let old_root = tmp.path().join("old_downloads");
        let new_root = tmp.path().join("new_downloads");
        let media = sample_media();
        let mid = seed_library_media(&db_path, &media);

        let ep1 = Episode {
            id: "ep-mp4".to_string(),
            number: 1.0,
            title: Some("Episode MP4".to_string()),
            released_at: None,
        };
        let ep2 = Episode {
            id: "ep-hls".to_string(),
            number: 2.0,
            title: Some("Episode HLS".to_string()),
            released_at: None,
        };
        let ep3 = Episode {
            id: "ep-active".to_string(),
            number: 3.0,
            title: Some("Episode Active".to_string()),
            released_at: None,
        };

        let mp4_dir = episode_output_dir(&old_root, &media, &ep1);
        let hls_dir = episode_output_dir(&old_root, &media, &ep2);
        let active_dir = episode_output_dir(&old_root, &media, &ep3);
        std::fs::create_dir_all(&mp4_dir).expect("mp4 dir");
        std::fs::create_dir_all(&hls_dir).expect("hls dir");
        std::fs::create_dir_all(&active_dir).expect("active dir");

        let old_mp4 = mp4_dir.join("video.mp4");
        let old_sub = mp4_dir.join("id.vtt");
        let old_m3u8 = hls_dir.join("index.m3u8");
        let old_seg = hls_dir.join("seg_00001.ts");
        let old_active = active_dir.join("video.mp4");
        std::fs::write(&old_mp4, b"mp4-bytes-12345").expect("mp4");
        std::fs::write(&old_sub, b"WEBVTT\n\n00:00.000 --> 00:01.000\nHalo\n").expect("sub");
        std::fs::write(&old_m3u8, b"#EXTM3U\n#EXTINF:2,\nseg_00001.ts\n").expect("m3u8");
        std::fs::write(&old_seg, b"ts-segment-bytes").expect("seg");
        std::fs::write(&old_active, b"active-part").expect("active");

        let db = Database::open(&db_path).expect("db");
        let mut ep_db_ids = Vec::new();
        for ep in [&ep1, &ep2, &ep3] {
            db.connection()
                .execute(
                    "INSERT INTO episode (media_id, remote_id, number, title) VALUES (?1, ?2, ?3, ?4)",
                    rusqlite::params![mid, ep.id, f64::from(ep.number), ep.title],
                )
                .expect("ep");
            ep_db_ids.push(db.connection().last_insert_rowid());
        }
        db.connection()
            .execute(
                "INSERT INTO download (episode_id, location, state, path, created_at, finished_at)
                 VALUES (?1, 'pc', 'done', ?2, 1000, 2000)",
                rusqlite::params![ep_db_ids[0], old_mp4.to_string_lossy().to_string()],
            )
            .expect("dl1");
        db.connection()
            .execute(
                "INSERT INTO download (episode_id, location, state, path, created_at, finished_at)
                 VALUES (?1, 'pc', 'done', ?2, 1000, 2000)",
                rusqlite::params![ep_db_ids[1], old_m3u8.to_string_lossy().to_string()],
            )
            .expect("dl2");
        db.connection()
            .execute(
                "INSERT INTO download (episode_id, location, state, path, created_at)
                 VALUES (?1, 'pc', 'downloading', ?2, 1000)",
                rusqlite::params![ep_db_ids[2], old_active.to_string_lossy().to_string()],
            )
            .expect("dl3");
        drop(db);

        let mgr = DownloadManager::new(
            db_path.clone(),
            old_root.clone(),
            NetClient::new().expect("net"),
            Arc::new(StaticResolver { sources: vec![] }),
        );

        let summary = mgr.relocate_downloads(new_root.clone()).expect("relocate");
        assert_eq!(summary.moved_count, 2);
        assert_eq!(summary.failed_count, 0);
        assert_eq!(summary.skipped_active, 1);
        assert_eq!(mgr.download_dir(), new_root);

        let new_mp4_dir = episode_output_dir(&new_root, &media, &ep1);
        let new_hls_dir = episode_output_dir(&new_root, &media, &ep2);
        assert!(!old_mp4.exists());
        assert!(!old_m3u8.exists());
        assert!(old_active.exists(), "active download must stay untouched");
        assert_eq!(
            std::fs::read(new_mp4_dir.join("video.mp4")).expect("r"),
            b"mp4-bytes-12345"
        );
        assert!(new_mp4_dir.join("id.vtt").exists());
        assert!(new_hls_dir.join("index.m3u8").exists());
        assert_eq!(
            std::fs::read(new_hls_dir.join("seg_00001.ts")).expect("r"),
            b"ts-segment-bytes"
        );

        let db = Database::open(&db_path).expect("db");
        let p1: String = db
            .connection()
            .query_row(
                "SELECT path FROM download WHERE episode_id = ?1",
                [ep_db_ids[0]],
                |r| r.get(0),
            )
            .expect("p1");
        let p2: String = db
            .connection()
            .query_row(
                "SELECT path FROM download WHERE episode_id = ?1",
                [ep_db_ids[1]],
                |r| r.get(0),
            )
            .expect("p2");
        assert_eq!(PathBuf::from(p1), new_mp4_dir.join("video.mp4"));
        assert_eq!(PathBuf::from(p2), new_hls_dir.join("index.m3u8"));
    }

    #[test]
    fn downloads_companion_dash_audio_alongside_mp4() {
        let tmp = TempDir::new().expect("tmp");
        let db_path = tmp.path().join("lumen.db");
        let dl_dir = tmp.path().join("downloads");
        let media = sample_media();
        seed_library_media(&db_path, &media);

        let video_bytes = b"video-m4s-payload-1234567890".to_vec();
        let audio_bytes = b"audio-m4a-payload-abcdefghij".to_vec();
        let mut routes = HashMap::new();
        routes.insert("/v.m4s".to_string(), video_bytes.clone());
        routes.insert("/a.m4s".to_string(), audio_bytes.clone());
        let (base_url, _hits, stop) = start_test_http_server(routes, 0);

        let resolver = Arc::new(StaticResolver {
            sources: vec![VideoSource {
                url: format!("{base_url}/v.m4s"),
                kind: StreamKind::Mp4,
                quality: Some("720p".to_string()),
                server: "Bilibili".to_string(),
                headers: vec![("X-Lumen-Audio-Url".to_string(), format!("{base_url}/a.m4s"))],
                subtitles: vec![],
            }],
        });

        let mgr = DownloadManager::new(db_path, dl_dir, NetClient::new().expect("net"), resolver);
        let item = mgr
            .enqueue(&media, &sample_ep("bili-1", 1.0), None, None)
            .expect("enqueue");
        let done = wait_for_state(&mgr, item.id, "done");
        stop.store(true, Ordering::SeqCst);

        let video_path = PathBuf::from(done.path.expect("video path"));
        let audio_path = video_path.parent().expect("parent").join("audio.m4a");
        assert_eq!(std::fs::read(&video_path).expect("read video"), video_bytes);
        assert_eq!(std::fs::read(&audio_path).expect("read audio"), audio_bytes);
    }
}
