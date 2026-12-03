//! El módulo de `src/hls/transport.rs`, que pide `super::adts_at`.
//!
//! El `src/hls.rs` de ytm-rs decodifica el audio con Symphonia para el reproductor de
//! escritorio; aquí solo hace falta sacar las tramas ADTS de cada segmento para guardarlas
//! en un `.aac` ([`segment_audio`]), así que de `src/hls.rs` se copian tal cual solo
//! `RATES`, `TIMESTAMP_OWNER`, `Adts`, `adts_at` e `id3`. `tests/shim_drift.rs` avisa si
//! cambian allá.

use std::ops::Range;

#[path = "../../../src/hls/transport.rs"]
pub(crate) mod transport;

/// AAC's sample rates, by ADTS index.
const RATES: [u32; 13] = [96_000, 88_200, 64_000, 48_000, 44_100, 32_000, 24_000, 22_050, 16_000, 12_000, 11_025, 8_000, 7_350];
/// The ID3 frame owner that carries a segment's start (a 33-bit, 90 kHz MPEG timestamp).
const TIMESTAMP_OWNER: &[u8] = b"com.apple.streaming.transportStreamTimestamp\0";

/// One ADTS frame in a segment.
#[derive(Debug, PartialEq)]
struct Adts {
    payload: Range<usize>,
    rate: u32,
    channels: u16,
    /// Where the next frame starts.
    next: usize,
}

/// The ADTS frame at `off` in `data`, if one starts there and fits.
fn adts_at(data: &[u8], off: usize) -> Option<Adts> {
    let h = data.get(off..off + 7)?;
    // Sync word, then layer 0.
    if h[0] != 0xFF || h[1] & 0xF6 != 0xF0 {
        return None;
    }
    // Without CRC protection the header is 7 bytes, with it 9.
    let header = if h[1] & 1 == 1 { 7 } else { 9 };
    let rate = *RATES.get(((h[2] >> 2) & 0xF) as usize)?;
    let channels = (((h[2] & 1) << 2) | (h[3] >> 6)) as u16;
    let len = (((h[3] & 3) as usize) << 11) | ((h[4] as usize) << 3) | ((h[5] as usize) >> 5);
    // One AAC frame per ADTS frame, as YouTube writes them.
    if len < header || off + len > data.len() || h[6] & 3 != 0 {
        return None;
    }
    Some(Adts { payload: off + header..off + len, rate, channels, next: off + len })
}

/// Where a segment's frames start (after its ID3 tag), and the start time the tag gives.
fn id3(data: &[u8]) -> (usize, Option<f64>) {
    if data.len() < 10 || &data[..3] != b"ID3" {
        return (0, None);
    }
    let size = data[6..10].iter().fold(0usize, |n, &b| (n << 7) | (b & 0x7F) as usize);
    let footer = if data[5] & 0x10 != 0 { 10 } else { 0 };
    let end = (10 + size + footer).min(data.len());
    let tag = &data[10..end];
    let ts = tag.windows(TIMESTAMP_OWNER.len()).position(|w| w == TIMESTAMP_OWNER).and_then(|i| {
        let b = tag.get(i + TIMESTAMP_OWNER.len()..i + TIMESTAMP_OWNER.len() + 8)?;
        let pts = u64::from_be_bytes(b.try_into().ok()?) & ((1 << 33) - 1);
        Some(pts as f64 / 90_000.0)
    });
    (end, ts)
}

/// Las tramas ADTS de un segmento HLS, para juntarlas en un `.aac`. YouTube manda el
/// segmento como MPEG-TS (empieza con 0x47) o como el "packed audio" de Apple: una
/// etiqueta ID3 y luego las tramas. Cada trama se revisa entera: un segmento cortado es
/// un error, nunca un archivo a medias.
pub(crate) fn segment_audio(segment: &[u8]) -> anyhow::Result<Vec<u8>> {
    if segment.first() == Some(&0x47) {
        return Ok(transport::unpack_audio(segment)?.to_vec());
    }
    let (tag_end, _) = id3(segment);
    // Como al abrir un stream en ytm-rs: la primera trama, en los primeros 4 KiB.
    let start = (tag_end..segment.len().min(tag_end + 4096))
        .find(|&o| adts_at(segment, o).is_some())
        .ok_or_else(|| anyhow::anyhow!("no AAC frames in HLS segment"))?;
    let mut offset = start;
    while offset < segment.len() {
        offset = adts_at(segment, offset).ok_or_else(|| anyhow::anyhow!("incomplete or invalid AAC frame in HLS segment"))?.next;
    }
    Ok(segment[start..].to_vec())
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Un seno de 440 Hz en AAC estéreo dentro de MPEG-TS (el de las pruebas de ytm-rs).
    const AAC_TS: &[u8] = include_bytes!("../../../src/hls/testdata/aac.ts");

    #[test]
    fn transport_stream_segment_gives_its_adts_frames() {
        let audio = segment_audio(AAC_TS).unwrap();
        assert_eq!(audio.len(), 1379);
        assert!(adts_at(&audio, 0).is_some());
    }

    #[test]
    fn packed_audio_segment_skips_its_id3_tag() {
        let adts = segment_audio(AAC_TS).unwrap();
        // Una etiqueta ID3 vacía (10 bytes de cabecera, tamaño 0) y las mismas tramas.
        let packed = [b"ID3\x04\x00\x00\x00\x00\x00\x00".as_slice(), adts.as_slice()].concat();
        assert_eq!(segment_audio(&packed).unwrap(), adts);
    }

    #[test]
    fn a_cut_segment_is_an_error() {
        let adts = segment_audio(AAC_TS).unwrap();
        assert!(segment_audio(&adts[..adts.len() - 1]).is_err());
    }
}
