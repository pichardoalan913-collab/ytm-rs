//! El motor de ytm-rs (la parte que habla con YouTube Music) como biblioteca para la
//! app de iPhone.
//!
//! Los archivos del motor se incluyen tal cual desde `src/` de ytm-rs con `#[path]`, sin
//! modificarlos, para traer las correcciones del autor con un `git merge`. Lo que esos
//! archivos piden del resto de la app de escritorio (`crate::backend`, `crate::proxy`,
//! `crate::vault`…) lo ponen los sustitutos de [`shim`], con las mismas firmas.
//!
//! En la app de escritorio el resto de la app usa todo lo que hay en esos archivos; aquí
//! solo se usa lo que necesita la app de iPhone, así que no se avisa de lo que sobra.

#[allow(dead_code)]
#[path = "../../../src/innertube.rs"]
mod innertube;
#[allow(dead_code)]
#[path = "../../../src/locale.rs"]
mod locale;
/// MP4 fragmentado (como lo da YouTube) a `.m4a` normal, para que el iPhone lo adelante
/// y sepa su duración.
#[allow(dead_code)]
#[path = "../../../src/m4a.rs"]
mod m4a;
#[allow(dead_code)]
#[path = "../../../src/lyrics.rs"]
mod lyrics;
#[allow(dead_code)]
#[path = "../../../src/model.rs"]
mod model;
#[allow(dead_code)]
#[path = "../../../src/webmusic.rs"]
mod webmusic;
#[allow(dead_code)]
#[path = "../../../src/ytm.rs"]
mod ytm;
#[allow(dead_code)]
#[path = "../../../src/ytmapi.rs"]
mod ytmapi;

/// `src/hls/transport.rs` (MPEG-TS → ADTS) dentro de su módulo, como en ytm-rs.
#[allow(dead_code)]
mod hls;

#[allow(dead_code)]
mod shim;

// Lo que la app usa del motor.
pub mod audio_file;
pub mod browse;
pub mod downloads;
pub mod dto;
pub mod engine;
pub mod ffi;
pub mod lyrics_api;
pub mod session;

// El motor los pide por la ruta de la app de escritorio (`crate::backend::…`).
use shim::{backend, i18n, jsc, link, proxy, turnstile, vault, video};

/// Milisegundos desde 1970, según el reloj del sistema (0 si está antes). Copia de
/// `unix_ms` en `src/main.rs`.
pub fn unix_ms() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_millis() as u64)
}

/// Segundos desde 1970, según el reloj del sistema. Copia de `unix_secs` en `src/main.rs`.
pub fn unix_secs() -> u64 {
    unix_ms() / 1000
}

/// Un texto por su id, como el `tr!` de `src/i18n.rs` (ver [`shim::i18n`]).
#[macro_export]
macro_rules! tr {
    ($id:literal) => {
        $crate::i18n::text($id)
    };
    ($id:literal, $($name:ident = $value:expr),+ $(,)?) => {
        $crate::i18n::format($id, &[$((stringify!($name), $crate::i18n::arg($value))),+])
    };
}
