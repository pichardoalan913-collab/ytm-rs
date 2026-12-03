//! Sustituto de `src/proxy.rs`: en el iPhone no hay Tor ni proxies, todo va directo.

use std::sync::OnceLock;
use std::time::Duration;

/// El ajuste de proxy. En el iPhone siempre está apagado.
pub struct Setting;

impl Setting {
    /// La dirección del proxy en uso: nunca hay una.
    pub fn resolve(&self) -> Option<String> {
        None
    }
}

/// El ajuste activo: apagado.
pub fn active() -> &'static Setting {
    static OFF: Setting = Setting;
    &OFF
}

/// El cliente para YouTube Music y sus streams. Uno solo para toda la app, para que
/// reutilice las conexiones; el user agent es el mismo de ytm-rs en la PC.
pub fn http() -> reqwest::Client {
    static HTTP: OnceLock<reqwest::Client> = OnceLock::new();
    HTTP.get_or_init(|| {
        reqwest::Client::builder()
            .no_proxy()
            .gzip(true)
            .connect_timeout(Duration::from_secs(15))
            .pool_idle_timeout(Duration::from_secs(30))
            // Un servidor que deja de mandar a media respuesta.
            .read_timeout(Duration::from_secs(30))
            .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0 Safari/537.36")
            .build()
            .unwrap_or_default()
    })
    .clone()
}

/// Sin proxy no hay otra salida que pedir.
pub fn can_switch_exit() -> bool {
    false
}

/// Sin proxy no se puede cambiar de salida.
pub async fn new_circuit(_available: impl AsyncFn(&reqwest::Client) -> bool) -> bool {
    false
}
