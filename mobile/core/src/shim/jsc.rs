//! Sustituto de `src/jsc.rs`. QuickJS resuelve los retos de los streams de la ruta con
//! sesión (`webmusic.rs`), que ytm-rs usa solo con Premium. La v1 de iPhone usa las rutas
//! sin sesión (`innertube.rs`), así que aquí todo devuelve error.

use std::path::Path;

const NOT_HERE: &str = "QuickJS no está en la versión de iPhone";

/// La versión del reproductor de YouTube, como en `src/jsc.rs`.
#[derive(Clone)]
pub struct Player {
    pub id: String,
    pub sts: u32,
}

pub struct Solver;

impl Solver {
    pub fn new(_data_dir: &Path) -> Self {
        Self
    }

    pub async fn player(&self, _http: &reqwest::Client) -> anyhow::Result<Player> {
        Err(anyhow::anyhow!(NOT_HERE))
    }

    pub fn ready(&self) -> bool {
        false
    }

    pub async fn warm(&self, _http: &reqwest::Client) -> anyhow::Result<()> {
        Err(anyhow::anyhow!(NOT_HERE))
    }

    pub async fn solve(&self, _player: &Player, _n: Option<String>, _sig: Option<String>) -> anyhow::Result<(Option<String>, Option<String>)> {
        Err(anyhow::anyhow!(NOT_HERE))
    }
}
