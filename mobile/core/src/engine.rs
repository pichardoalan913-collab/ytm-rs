//! El motor ya iniciado: la API de YouTube Music, el cliente HTTP, las letras y la caché
//! de audio. Uno solo para toda la app, con su propio runtime de tokio.

use std::path::PathBuf;
use std::sync::OnceLock;

use crate::audio_file::AudioCache;
use crate::downloads::Downloads;
use crate::locale::Locale;
use crate::lyrics;
use crate::ytmapi::Api;

pub struct Engine {
    pub api: Api,
    pub http: reqwest::Client,
    pub lyrics: lyrics::Client,
    pub cache: AudioCache,
    /// Lo descargado para escuchar sin conexión, en `<data_dir>/downloads/`.
    pub downloads: Downloads,
    pub data_dir: PathBuf,
}

static ENGINE: OnceLock<Engine> = OnceLock::new();

/// El runtime donde corre todo el motor.
pub fn rt() -> &'static tokio::runtime::Runtime {
    static RT: OnceLock<tokio::runtime::Runtime> = OnceLock::new();
    RT.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread().enable_all().thread_name("ytm-motor").build().expect("no se pudo crear el runtime de tokio")
    })
}

/// Inicia el motor. `data_dir` guarda el estado de la API (y la sesión, si la hay en el
/// vault); `cache_dir`, el audio. Llamarlo otra vez no hace nada: Flutter puede reiniciar
/// la parte de Dart sin reiniciar la biblioteca.
pub fn init(data_dir: PathBuf, cache_dir: PathBuf, cache_limit_bytes: u64) -> anyhow::Result<()> {
    if ENGINE.get().is_some() {
        return Ok(());
    }
    std::fs::create_dir_all(&data_dir)?;
    std::fs::create_dir_all(&cache_dir)?;
    let http = crate::proxy::http();
    let downloads = Downloads::open(data_dir.join("downloads"));
    exclude_from_backup(downloads.dir());
    let engine = Engine {
        api: Api::new(&data_dir),
        lyrics: lyrics::Client::new(http.clone(), &data_dir),
        http,
        cache: AudioCache::new(cache_dir, cache_limit_bytes),
        downloads,
        data_dir,
    };
    // Si otro hilo lo inició primero, se queda el suyo.
    let _ = ENGINE.set(engine);
    Ok(())
}

/// Las descargas pueden ser gigas: no van al respaldo de iCloud (ver
/// `rust_builder/ios/Classes/backup.m`). Se vuelve a marcar en cada arranque, por si la
/// carpeta se creó de nuevo.
#[cfg(target_os = "ios")]
fn exclude_from_backup(dir: &std::path::Path) {
    use std::os::unix::ffi::OsStrExt;
    unsafe extern "C" {
        fn ytm_exclude_from_backup(path: *const std::ffi::c_char) -> i32;
    }
    if let Err(e) = std::fs::create_dir_all(dir) {
        log::warn!("couldn't create {}: {e}", dir.display());
        return;
    }
    let Ok(path) = std::ffi::CString::new(dir.as_os_str().as_bytes()) else { return };
    // SAFETY: `path` es un texto terminado en 0 que vive durante la llamada.
    if unsafe { ytm_exclude_from_backup(path.as_ptr()) } == 0 {
        log::warn!("couldn't exclude {} from the iCloud backup", dir.display());
    }
}

#[cfg(not(target_os = "ios"))]
fn exclude_from_backup(_: &std::path::Path) {}

/// El motor iniciado.
pub fn engine() -> anyhow::Result<&'static Engine> {
    ENGINE.get().ok_or_else(|| anyhow::anyhow!("motor no iniciado"))
}

/// Hay una sesión iniciada.
pub fn auth(e: &Engine) -> bool {
    e.api.account().is_some()
}

/// El idioma (`hl`) y el país (`gl`) en que YouTube Music contesta: los títulos de
/// Inicio, las listas de éxitos. Uno que YouTube no tiene queda en inglés de EE. UU.
pub fn set_locale(hl: Option<&str>, gl: Option<&str>) -> anyhow::Result<()> {
    engine()?.api.set_locale(Locale::from_codes(hl, gl));
    Ok(())
}
