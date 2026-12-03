//! Sustituto de `src/turnstile.rs`. Better Lyrics pide resolver Cloudflare Turnstile en
//! un WebView; en la v1 de iPhone no está, así que sus letras no se piden.

use std::path::PathBuf;

pub fn obtain(_profile_dir: PathBuf) -> anyhow::Result<String> {
    Err(anyhow::anyhow!("Turnstile no está en la versión de iPhone"))
}
