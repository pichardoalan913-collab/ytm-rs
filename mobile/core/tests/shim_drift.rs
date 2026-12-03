//! Lo que los sustitutos copian tal cual de ytm-rs sigue igual que allá.
//!
//! Si una de estas pruebas falla tras un `git merge upstream/main`, el autor cambió ese
//! bloque: se vuelve a copiar al sustituto (y se revisa si la app usa lo que cambió).

const UPSTREAM_BACKEND: &str = include_str!("../../../src/backend.rs");
const SHIM_BACKEND: &str = include_str!("../src/shim/backend.rs");
const UPSTREAM_LINK: &str = include_str!("../../../src/link.rs");
const SHIM_LINK: &str = include_str!("../src/shim/link.rs");
const UPSTREAM_HLS: &str = include_str!("../../../src/hls.rs");
const SHIM_HLS: &str = include_str!("../src/hls.rs");
const UPSTREAM_MAIN: &str = include_str!("../../../src/main.rs");
const SHIM_LIB: &str = include_str!("../src/lib.rs");
const UPSTREAM_VIDEO: &str = include_str!("../../../src/video.rs");
const SHIM_VIDEO: &str = include_str!("../src/shim/video.rs");

/// Los bloques de `src/backend.rs` que copia `shim/backend.rs`.
const BACKEND_BLOCKS: &[&str] = &[
    "pub struct Collection",
    "pub struct PlaylistSort",
    "impl Collection",
    "pub struct ArtistReleaseSource",
    "pub type ArtistReleasePage",
    "pub enum ArtistReleaseLoad",
    "pub struct ArtistReleaseShelf",
    "impl ArtistReleaseShelf",
    "pub struct ArtistPage",
    "pub struct Library",
    "pub const LIKE_GAP",
];

/// La línea empieza con la firma `name` (y no con una más larga: `Collection` no es
/// `Collections`).
fn starts_item(line: &str, name: &str) -> bool {
    line.strip_prefix(name).is_some_and(|rest| !rest.starts_with(|c: char| c.is_alphanumeric() || c == '_'))
}

/// El bloque que empieza con la firma `name`, hasta la llave que lo cierra (o hasta el
/// `;` de un `type` o `const`), sin espacios al final de línea.
fn block(src: &str, name: &str) -> String {
    let lines: Vec<&str> = src.lines().collect();
    let start = lines.iter().position(|l| starts_item(l, name)).unwrap_or_else(|| panic!("no está `{name}`"));
    let (mut depth, mut opened, mut out) = (0i32, false, Vec::new());
    for line in &lines[start..] {
        let line = line.trim_end();
        out.push(line);
        for c in line.chars() {
            match c {
                '{' => {
                    depth += 1;
                    opened = true;
                }
                '}' => depth -= 1,
                _ => {}
            }
        }
        if (opened && depth <= 0) || (!opened && line.ends_with(';')) {
            break;
        }
    }
    out.join("\n")
}

#[test]
fn backend_types_match_upstream() {
    for name in BACKEND_BLOCKS {
        assert_eq!(block(UPSTREAM_BACKEND, name), block(SHIM_BACKEND, name), "{name} cambió en upstream: recopiar");
    }
}

#[test]
fn link_page_matches_upstream() {
    for name in ["pub fn page", "fn is_id"] {
        assert_eq!(block(UPSTREAM_LINK, name), block(SHIM_LINK, name), "{name} cambió en upstream: recopiar");
    }
}

#[test]
fn hls_adts_matches_upstream() {
    for name in ["const RATES", "const TIMESTAMP_OWNER", "struct Adts", "fn adts_at", "fn id3"] {
        assert_eq!(block(UPSTREAM_HLS, name), block(SHIM_HLS, name), "{name} cambió en upstream: recopiar");
    }
}

#[test]
fn mp4_boxes_match_upstream() {
    for name in ["pub(crate) fn be32", "pub(crate) fn be64", "pub(crate) fn boxes", "pub(crate) fn find"] {
        assert_eq!(block(UPSTREAM_VIDEO, name), block(SHIM_VIDEO, name), "{name} cambió en upstream: recopiar");
    }
}

#[test]
fn clock_matches_upstream() {
    for name in ["pub fn unix_ms", "pub fn unix_secs"] {
        assert_eq!(block(UPSTREAM_MAIN, name), block(SHIM_LIB, name), "{name} cambió en upstream: recopiar");
    }
}

#[test]
fn block_stops_at_its_own_closing_brace() {
    let src = "struct A {\n    x: u8,\n}\n\nstruct AB {\n    y: u8,  \n}\nconst C: u8 = 1;\nfn d() {}\n";
    assert_eq!(block(src, "struct A"), "struct A {\n    x: u8,\n}");
    assert_eq!(block(src, "struct AB"), "struct AB {\n    y: u8,\n}");
    assert_eq!(block(src, "const C"), "const C: u8 = 1;");
    assert_eq!(block(src, "fn d"), "fn d() {}");
}
