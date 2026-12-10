use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicI64, AtomicU8, AtomicUsize, Ordering};
use std::sync::Mutex;

use aes::cipher::block_padding::Pkcs7;
use aes::cipher::{BlockDecryptMut, KeyIvInit};
use lumen_model::VideoSource;
use m3u8_rs::{KeyMethod, MediaPlaylist, Playlist};
use reqwest::blocking::Client;
use url::Url;

use crate::error::DownloadError;
use crate::mp4::{build_header_map, check_control, download_subtitles};

type Aes128CbcDec = cbc::Decryptor<aes::Aes128>;

#[derive(Clone)]
struct ResolvedSegment {
    index: usize,
    url: String,
    duration: f32,
    aes_key: Option<[u8; 16]>,
    aes_iv: Option<[u8; 16]>,
}

pub fn download_hls<F>(
    client: &Client,
    source: &VideoSource,
    preferred_quality: Option<&str>,
    output_dir: &Path,
    max_segments: usize,
    ctrl: &AtomicU8,
    on_progress: F,
) -> Result<PathBuf, DownloadError>
where
    F: Fn(i64, Option<i64>) + Send + Sync,
{
    fs::create_dir_all(output_dir)?;
    let headers = build_header_map(&source.headers)?;
    let root_url = Url::parse(&source.url)?;
    let root_bytes = fetch_bytes(client, &root_url, &headers)?;

    let (media_url, media_playlist) = resolve_media_playlist(
        client,
        &root_url,
        &root_bytes,
        &headers,
        preferred_quality.or(source.quality.as_deref()),
    )?;

    let segments = resolve_segments(client, &media_url, &media_playlist, &headers)?;
    if segments.is_empty() {
        return Err(DownloadError::Message(
            "playlist HLS tidak memiliki segmen".to_string(),
        ));
    }

    let total_count = segments.len();
    let completed_segments = AtomicUsize::new(0);
    let bytes_done = AtomicI64::new(0);
    let next_idx = AtomicUsize::new(0);
    let first_err: Mutex<Option<DownloadError>> = Mutex::new(None);
    let workers = max_segments.clamp(1, 8).min(total_count);

    std::thread::scope(|scope| {
        for _ in 0..workers {
            scope.spawn(|| loop {
                if let Err(err) = check_control(ctrl) {
                    record_error(&first_err, err);
                    return;
                }
                if first_err.lock().map(|g| g.is_some()).unwrap_or(true) {
                    return;
                }
                let idx = next_idx.fetch_add(1, Ordering::SeqCst);
                if idx >= total_count {
                    return;
                }
                let seg = &segments[idx];
                let seg_path = output_dir.join(format!("seg_{:05}.ts", seg.index));
                let part_path = output_dir.join(format!("seg_{:05}.ts.part", seg.index));

                let seg_size = if let Ok(meta) = fs::metadata(&seg_path) {
                    meta.len() as i64
                } else {
                    match fetch_and_decrypt_segment(client, seg, &headers) {
                        Ok(data) => {
                            if let Err(io_err) = fs::write(&part_path, &data)
                                .and_then(|_| fs::rename(&part_path, &seg_path))
                            {
                                record_error(&first_err, DownloadError::Io(io_err));
                                return;
                            }
                            data.len() as i64
                        }
                        Err(err) => {
                            record_error(&first_err, err);
                            return;
                        }
                    }
                };

                let done_now = completed_segments.fetch_add(1, Ordering::SeqCst) + 1;
                let total_bytes_so_far =
                    bytes_done.fetch_add(seg_size, Ordering::SeqCst) + seg_size;
                let estimated_total = if done_now > 0 {
                    Some((total_bytes_so_far * total_count as i64) / done_now as i64)
                } else {
                    None
                };
                on_progress(total_bytes_so_far, estimated_total);
            });
        }
    });

    if let Some(err) = first_err
        .into_inner()
        .map_err(|e| DownloadError::Message(e.to_string()))?
    {
        return Err(err);
    }

    let final_bytes = bytes_done.load(Ordering::SeqCst);
    on_progress(final_bytes, Some(final_bytes));

    let index_path = output_dir.join("index.m3u8");
    write_local_playlist(&index_path, &segments)?;
    download_subtitles(client, &source.subtitles, &source.headers, output_dir);
    Ok(index_path)
}

fn resolve_media_playlist(
    client: &Client,
    url: &Url,
    bytes: &[u8],
    headers: &reqwest::header::HeaderMap,
    preferred_quality: Option<&str>,
) -> Result<(Url, MediaPlaylist), DownloadError> {
    let parsed = m3u8_rs::parse_playlist_res(bytes)
        .map_err(|e| DownloadError::Message(format!("gagal parse playlist HLS: {e:?}")))?;
    match parsed {
        Playlist::MediaPlaylist(mp) => Ok((url.clone(), mp)),
        Playlist::MasterPlaylist(master) => {
            let target_height = preferred_quality.and_then(parse_height_hint);
            let variant = master
                .variants
                .iter()
                .filter(|v| !v.is_i_frame)
                .max_by_key(|v| {
                    let h_match = target_height
                        .and_then(|th| {
                            v.resolution
                                .map(|r| u64::from(r.height == th) * 100_000_000)
                        })
                        .unwrap_or(0);
                    h_match + v.bandwidth
                })
                .ok_or_else(|| {
                    DownloadError::Message("master playlist HLS tidak memiliki varian".to_string())
                })?;
            let variant_url = url.join(&variant.uri)?;
            let variant_bytes = fetch_bytes(client, &variant_url, headers)?;
            let sub = m3u8_rs::parse_playlist_res(&variant_bytes)
                .map_err(|e| DownloadError::Message(format!("gagal parse varian HLS: {e:?}")))?;
            match sub {
                Playlist::MediaPlaylist(mp) => Ok((variant_url, mp)),
                Playlist::MasterPlaylist(_) => Err(DownloadError::Message(
                    "master playlist bertingkat tidak didukung".to_string(),
                )),
            }
        }
    }
}

fn resolve_segments(
    client: &Client,
    playlist_url: &Url,
    playlist: &MediaPlaylist,
    headers: &reqwest::header::HeaderMap,
) -> Result<Vec<ResolvedSegment>, DownloadError> {
    let mut current_key: Option<[u8; 16]> = None;
    let mut current_iv_override: Option<[u8; 16]> = None;
    let mut out = Vec::with_capacity(playlist.segments.len());

    for (idx, seg) in playlist.segments.iter().enumerate() {
        if let Some(key) = &seg.key {
            match &key.method {
                KeyMethod::None => {
                    current_key = None;
                    current_iv_override = None;
                }
                KeyMethod::AES128 => {
                    let uri = key.uri.as_deref().ok_or_else(|| {
                        DownloadError::Message("URI kunci AES-128 tidak tersedia".to_string())
                    })?;
                    let key_url = playlist_url.join(uri)?;
                    let raw_key = fetch_bytes(client, &key_url, headers)?;
                    let arr: [u8; 16] = raw_key.try_into().map_err(|_| {
                        DownloadError::Message("panjang kunci AES-128 harus 16 byte".to_string())
                    })?;
                    current_key = Some(arr);
                    current_iv_override = match key.iv.as_deref() {
                        Some(iv_str) => Some(parse_hex_iv(iv_str)?),
                        None => None,
                    };
                }
                other => {
                    return Err(DownloadError::Message(format!(
                        "metode enkripsi HLS tidak didukung: {other:?}"
                    )));
                }
            }
        }

        let seg_url = playlist_url.join(&seg.uri)?;
        let seq_num = playlist.media_sequence + idx as u64;
        let iv = current_key
            .map(|_| current_iv_override.unwrap_or_else(|| u128::from(seq_num).to_be_bytes()));

        out.push(ResolvedSegment {
            index: idx,
            url: seg_url.to_string(),
            duration: seg.duration,
            aes_key: current_key,
            aes_iv: iv,
        });
    }
    Ok(out)
}

fn fetch_and_decrypt_segment(
    client: &Client,
    seg: &ResolvedSegment,
    headers: &reqwest::header::HeaderMap,
) -> Result<Vec<u8>, DownloadError> {
    let url = Url::parse(&seg.url)?;
    let mut data = fetch_bytes(client, &url, headers)?;
    if let (Some(key), Some(iv)) = (seg.aes_key, seg.aes_iv) {
        let dec = Aes128CbcDec::new_from_slices(&key, &iv)
            .map_err(|e| DownloadError::Message(format!("inisialisasi AES-128 gagal: {e}")))?;
        data = dec
            .decrypt_padded_vec_mut::<Pkcs7>(&data)
            .map_err(|e| DownloadError::Message(format!("dekripsi AES-128 gagal: {e}")))?;
    }
    Ok(data)
}

fn write_local_playlist(path: &Path, segments: &[ResolvedSegment]) -> Result<(), DownloadError> {
    let max_dur = segments
        .iter()
        .map(|s| s.duration.ceil() as u64)
        .max()
        .unwrap_or(10)
        .max(1);
    let mut text = String::new();
    text.push_str("#EXTM3U\n");
    text.push_str("#EXT-X-VERSION:3\n");
    text.push_str(&format!("#EXT-X-TARGETDURATION:{max_dur}\n"));
    text.push_str("#EXT-X-MEDIA-SEQUENCE:0\n");
    for seg in segments {
        text.push_str(&format!("#EXTINF:{:.3},\n", seg.duration));
        text.push_str(&format!("seg_{:05}.ts\n", seg.index));
    }
    text.push_str("#EXT-X-ENDLIST\n");
    fs::write(path, text)?;
    Ok(())
}

fn fetch_bytes(
    client: &Client,
    url: &Url,
    headers: &reqwest::header::HeaderMap,
) -> Result<Vec<u8>, DownloadError> {
    let resp = client
        .get(url.clone())
        .headers(headers.clone())
        .send()?
        .error_for_status()?;
    Ok(resp.bytes()?.to_vec())
}

fn parse_hex_iv(raw: &str) -> Result<[u8; 16], DownloadError> {
    let trimmed = raw
        .trim()
        .strip_prefix("0x")
        .or_else(|| raw.trim().strip_prefix("0X"))
        .unwrap_or(raw.trim());
    let padded = format!("{trimmed:0>32}");
    let mut out = [0u8; 16];
    for i in 0..16 {
        let slice = &padded[i * 2..i * 2 + 2];
        out[i] = u8::from_str_radix(slice, 16)
            .map_err(|_| DownloadError::Message(format!("IV AES-128 tidak valid: {raw}")))?;
    }
    Ok(out)
}

fn parse_height_hint(q: &str) -> Option<u64> {
    let digits: String = q.chars().filter(|c| c.is_ascii_digit()).collect();
    digits.parse::<u64>().ok()
}

fn record_error(slot: &Mutex<Option<DownloadError>>, err: DownloadError) {
    if let Ok(mut guard) = slot.lock() {
        if guard.is_none() {
            *guard = Some(err);
        }
    }
}
