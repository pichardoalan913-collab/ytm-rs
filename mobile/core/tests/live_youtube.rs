//! Contra YouTube Music de verdad, sin sesión. Ignoradas por defecto: YouTube puede tratar
//! las IPs de GitHub como bot. Corren en el job `live` de `mobile-core.yml`.

use ytm_mobile_core::{browse, engine};

fn init_tmp() {
    let dir = std::env::temp_dir().join(format!("ytm-mobile-live-{}", std::process::id()));
    engine::init(dir.join("data"), dir.join("cache"), 50 << 20).unwrap();
}

#[test]
#[ignore]
fn search_finds_songs() {
    init_tmp();
    let r = engine::rt().block_on(browse::search("Bad Bunny Tití Me Preguntó")).unwrap();
    assert!(!r.songs.is_empty());
}

#[test]
#[ignore]
fn radio_has_tracks() {
    init_tmp();
    assert!(engine::rt().block_on(browse::radio("UTH1VNHLjng")).unwrap().len() >= 10);
}

#[test]
#[ignore]
fn home_has_shelves() {
    init_tmp();
    assert!(!engine::rt().block_on(browse::home()).unwrap().is_empty());
}
