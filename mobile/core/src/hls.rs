//! El módulo de `src/hls/transport.rs`, que pide `super::adts_at`.
//!
//! El `src/hls.rs` de ytm-rs decodifica el audio con Symphonia para el reproductor de
//! escritorio; aquí solo hace falta sacar las tramas ADTS de los segmentos MPEG-TS
//! (`transport::unpack_audio`), así que de `src/hls.rs` se copian tal cual solo
//! `RATES`, `Adts` y `adts_at`. `tests/shim_drift.rs` avisa si cambian allá.

use std::ops::Range;

#[path = "../../../src/hls/transport.rs"]
pub(crate) mod transport;

/// AAC's sample rates, by ADTS index.
const RATES: [u32; 13] = [96_000, 88_200, 64_000, 48_000, 44_100, 32_000, 24_000, 22_050, 16_000, 12_000, 11_025, 8_000, 7_350];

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
