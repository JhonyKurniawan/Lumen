//! Pure-Rust Windows `.ico` normalizer for Flutter image decoding.
//!
//! Flutter's Skia decoder natively decodes PNG and BMP, but rejects `.ico` containers.
//! This module extracts the largest entry from an `.ico` container and either returns its
//! embedded PNG directly or converts its DIB bitmap + AND transparency mask into a standard
//! 32-bit BGRA BMP.

const PNG_MAGIC: [u8; 8] = [0x89, b'P', b'N', b'G', 0x0D, 0x0A, 0x1A, 0x0A];

/// Returns `true` when `bytes` begins with a Windows ICO header (`reserved=0, type=1`).
pub fn is_ico(bytes: &[u8]) -> bool {
    bytes.len() >= 22
        && bytes[0] == 0
        && bytes[1] == 0
        && bytes[2] == 1
        && bytes[3] == 0
        && u16::from_le_bytes([bytes[4], bytes[5]]) > 0
}

/// Converts an `.ico` buffer into PNG or 32-bit BGRA BMP bytes so Flutter can decode it.
/// Non-ICO buffers (or malformed ICOs) are returned unchanged.
pub fn normalize_image_bytes(bytes: Vec<u8>) -> Vec<u8> {
    if !is_ico(&bytes) {
        return bytes;
    }
    convert_ico(&bytes).unwrap_or(bytes)
}

fn convert_ico(bytes: &[u8]) -> Option<Vec<u8>> {
    let count = usize::from(u16::from_le_bytes([bytes[4], bytes[5]]));
    let mut best: Option<(usize, usize, usize)> = None; // (area, offset, size)

    for i in 0..count {
        let dir = 6 + i * 16;
        if dir + 16 > bytes.len() {
            break;
        }
        let w = if bytes[dir] == 0 {
            256usize
        } else {
            usize::from(bytes[dir])
        };
        let h = if bytes[dir + 1] == 0 {
            256usize
        } else {
            usize::from(bytes[dir + 1])
        };
        let size = u32::from_le_bytes([
            bytes[dir + 8],
            bytes[dir + 9],
            bytes[dir + 10],
            bytes[dir + 11],
        ]) as usize;
        let offset = u32::from_le_bytes([
            bytes[dir + 12],
            bytes[dir + 13],
            bytes[dir + 14],
            bytes[dir + 15],
        ]) as usize;
        if offset.checked_add(size)? > bytes.len() || size < 16 {
            continue;
        }
        let area = w * h;
        if best.is_none_or(|(best_area, _, _)| area > best_area) {
            best = Some((area, offset, size));
        }
    }

    let (_, offset, size) = best?;
    let entry = &bytes[offset..offset + size];
    if entry.starts_with(&PNG_MAGIC) {
        return Some(entry.to_vec());
    }
    dib_to_bgra_bmp(entry)
}

fn dib_to_bgra_bmp(dib: &[u8]) -> Option<Vec<u8>> {
    if dib.len() < 40 {
        return None;
    }
    let header_size = u32::from_le_bytes([dib[0], dib[1], dib[2], dib[3]]) as usize;
    if header_size < 40 || header_size > dib.len() {
        return None;
    }
    let width = i32::from_le_bytes([dib[4], dib[5], dib[6], dib[7]]);
    let raw_height = i32::from_le_bytes([dib[8], dib[9], dib[10], dib[11]]);
    let bpp = u16::from_le_bytes([dib[14], dib[15]]);
    let compression = u32::from_le_bytes([dib[16], dib[17], dib[18], dib[19]]);
    let clr_used = u32::from_le_bytes([dib[32], dib[33], dib[34], dib[35]]) as usize;

    if width <= 0 || raw_height == 0 || compression != 0 {
        return None;
    }
    let w = width as usize;
    // ICO DIBs store height as 2 * image_height (XOR bitmap + AND transparency mask).
    let abs_h = raw_height.unsigned_abs() as usize;
    let h = if abs_h >= 2 { abs_h / 2 } else { abs_h };
    if w > 1024 || h > 1024 {
        return None;
    }

    let palette_entries = if bpp <= 8 {
        if clr_used > 0 {
            clr_used
        } else {
            1usize << bpp
        }
    } else {
        0
    };
    let palette_start = header_size;
    let palette_bytes = palette_entries.checked_mul(4)?;
    let xor_start = palette_start.checked_add(palette_bytes)?;
    let xor_stride = w.checked_mul(usize::from(bpp))?.div_ceil(32) * 4;
    let xor_size = xor_stride.checked_mul(h)?;
    let and_start = xor_start.checked_add(xor_size)?;
    let and_stride = w.div_ceil(32) * 4;
    let and_size = and_stride.checked_mul(h)?;

    if and_start > dib.len() {
        return None;
    }
    let has_and_mask = and_start.checked_add(and_size)? <= dib.len();

    let mut pixels = vec![0u8; w.checked_mul(h)?.checked_mul(4)?];
    for y in 0..h {
        let xor_row = &dib[xor_start + y * xor_stride..xor_start + (y + 1) * xor_stride];
        for x in 0..w {
            let transparent = has_and_mask && {
                let mask_byte = dib[and_start + y * and_stride + (x / 8)];
                ((mask_byte >> (7 - (x % 8))) & 1) != 0
            };
            let (b, g, r, a) = match bpp {
                32 => {
                    let o = x * 4;
                    let alpha = xor_row[o + 3];
                    (
                        xor_row[o],
                        xor_row[o + 1],
                        xor_row[o + 2],
                        if alpha == 0 && !transparent { 0 } else { alpha },
                    )
                }
                24 => {
                    let o = x * 3;
                    (
                        xor_row[o],
                        xor_row[o + 1],
                        xor_row[o + 2],
                        if transparent { 0 } else { 255 },
                    )
                }
                8 => {
                    let idx = usize::from(xor_row[x]);
                    palette_rgba(dib, palette_start, palette_entries, idx, transparent)
                }
                4 => {
                    let byte = xor_row[x / 2];
                    let idx = usize::from(if x % 2 == 0 { byte >> 4 } else { byte & 0x0F });
                    palette_rgba(dib, palette_start, palette_entries, idx, transparent)
                }
                1 => {
                    let idx = usize::from((xor_row[x / 8] >> (7 - (x % 8))) & 1);
                    palette_rgba(dib, palette_start, palette_entries, idx, transparent)
                }
                _ => return None,
            };
            let dst = (y * w + x) * 4;
            pixels[dst] = b;
            pixels[dst + 1] = g;
            pixels[dst + 2] = r;
            pixels[dst + 3] = a;
        }
    }

    let pixel_offset = 14u32 + 40u32;
    let total_size = pixel_offset + pixels.len() as u32;
    let mut out = Vec::with_capacity(total_size as usize);
    // BITMAPFILEHEADER (14 bytes)
    out.extend_from_slice(b"BM");
    out.extend_from_slice(&total_size.to_le_bytes());
    out.extend_from_slice(&0u32.to_le_bytes());
    out.extend_from_slice(&pixel_offset.to_le_bytes());
    // BITMAPINFOHEADER (40 bytes, bottom-up 32-bit BGRA)
    out.extend_from_slice(&40u32.to_le_bytes());
    out.extend_from_slice(&(w as i32).to_le_bytes());
    out.extend_from_slice(&(h as i32).to_le_bytes());
    out.extend_from_slice(&1u16.to_le_bytes()); // planes
    out.extend_from_slice(&32u16.to_le_bytes()); // bpp
    out.extend_from_slice(&0u32.to_le_bytes()); // BI_RGB
    out.extend_from_slice(&(pixels.len() as u32).to_le_bytes());
    out.extend_from_slice(&0i32.to_le_bytes());
    out.extend_from_slice(&0i32.to_le_bytes());
    out.extend_from_slice(&0u32.to_le_bytes());
    out.extend_from_slice(&0u32.to_le_bytes());
    out.extend_from_slice(&pixels);
    Some(out)
}

fn palette_rgba(
    dib: &[u8],
    palette_start: usize,
    palette_entries: usize,
    idx: usize,
    transparent: bool,
) -> (u8, u8, u8, u8) {
    if idx >= palette_entries {
        return (0, 0, 0, 0);
    }
    let off = palette_start + idx * 4;
    (
        dib[off],
        dib[off + 1],
        dib[off + 2],
        if transparent { 0 } else { 255 },
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn extracts_embedded_png_from_ico() {
        let mut fake_png = PNG_MAGIC.to_vec();
        fake_png.extend_from_slice(&[0, 0, 0, 0, b'I', b'H', b'D', b'R']);
        let mut ico = Vec::new();
        ico.extend_from_slice(&[0, 0, 1, 0, 1, 0]);
        ico.extend_from_slice(&[32, 32, 0, 0, 1, 0, 32, 0]);
        ico.extend_from_slice(&(fake_png.len() as u32).to_le_bytes());
        ico.extend_from_slice(&22u32.to_le_bytes());
        ico.extend_from_slice(&fake_png);

        assert!(is_ico(&ico));
        let out = normalize_image_bytes(ico);
        assert_eq!(out, fake_png);
    }

    #[test]
    fn converts_paletted_8bit_ico_dib_to_32bit_bmp_with_transparency() {
        // Build a tiny 2x2 8-bit ICO DIB with 2 palette colors and an AND transparency mask.
        let mut dib = Vec::new();
        dib.extend_from_slice(&40u32.to_le_bytes()); // biSize
        dib.extend_from_slice(&2i32.to_le_bytes()); // biWidth = 2
        dib.extend_from_slice(&4i32.to_le_bytes()); // biHeight = 2*2 (XOR + AND)
        dib.extend_from_slice(&1u16.to_le_bytes()); // biPlanes
        dib.extend_from_slice(&8u16.to_le_bytes()); // biBitCount
        dib.extend_from_slice(&0u32.to_le_bytes()); // biCompression
        dib.extend_from_slice(&0u32.to_le_bytes()); // biSizeImage
        dib.extend_from_slice(&0i32.to_le_bytes());
        dib.extend_from_slice(&0i32.to_le_bytes());
        dib.extend_from_slice(&2u32.to_le_bytes()); // biClrUsed = 2
        dib.extend_from_slice(&0u32.to_le_bytes());
        // Palette: color 0 = red (B=0,G=0,R=255), color 1 = blue (B=255,G=0,R=0)
        dib.extend_from_slice(&[0, 0, 255, 0, 255, 0, 0, 0]);
        // XOR bitmap (2 rows, padded to 4 bytes each)
        dib.extend_from_slice(&[0, 1, 0, 0]);
        dib.extend_from_slice(&[1, 0, 0, 0]);
        // AND mask (2 rows, padded to 4 bytes each): pixel (0,0) transparent (bit 7 = 1), rest opaque
        dib.extend_from_slice(&[0x80, 0, 0, 0]);
        dib.extend_from_slice(&[0x00, 0, 0, 0]);

        let mut ico = Vec::new();
        ico.extend_from_slice(&[0, 0, 1, 0, 1, 0]);
        ico.extend_from_slice(&[2, 2, 2, 0, 1, 0, 8, 0]);
        ico.extend_from_slice(&(dib.len() as u32).to_le_bytes());
        ico.extend_from_slice(&22u32.to_le_bytes());
        ico.extend_from_slice(&dib);

        let bmp = normalize_image_bytes(ico);
        assert_eq!(&bmp[0..2], b"BM");
        assert_eq!(i32::from_le_bytes([bmp[18], bmp[19], bmp[20], bmp[21]]), 2);
        assert_eq!(i32::from_le_bytes([bmp[22], bmp[23], bmp[24], bmp[25]]), 2);
        assert_eq!(u16::from_le_bytes([bmp[28], bmp[29]]), 32);
        // Pixel (0,0) transparent red: BGRA = [0, 0, 255, 0]
        assert_eq!(&bmp[54..58], &[0, 0, 255, 0]);
        // Pixel (1,0) opaque blue: BGRA = [255, 0, 0, 255]
        assert_eq!(&bmp[58..62], &[255, 0, 0, 255]);
    }
}
