//! La sesión de YouTube Music: entrar con las cookies que deja la ventana de Google,
//! salir, y lo que se guarda en el Llavero de iOS.
//!
//! El motor guarda la sesión en su vault, que en el iPhone vive en memoria
//! ([`crate::vault`]): la app lo llena con lo del Llavero al abrir ([`restore`]) y guarda
//! en el Llavero lo que cambió ([`take_vault_changes`]) al entrar, al salir y cada tanto,
//! porque YouTube va rotando las cookies.

use crate::dto::AccountDto;
use crate::engine::engine;
use crate::{browse, vault};

/// Carga lo guardado en el Llavero. Antes de [`crate::engine::init`], para que el motor
/// encuentre la sesión al arrancar.
pub fn restore(entries: Vec<(String, Vec<u8>)>) {
    vault::preload(entries);
}

/// Entra con las cookies de youtube.com que deja la ventana de inicio de sesión de
/// Google, como `set_cookie` en `src/backend.rs`.
pub async fn sign_in_with_cookie(cookie: &str) -> anyhow::Result<AccountDto> {
    let cookie = cookie.trim();
    anyhow::ensure!(!cookie.is_empty(), "no youtube.com cookies found");
    let e = engine()?;
    let session = e.api.session_from_cookie(cookie).await.inspect_err(|err| {
        // Solo los nombres, nunca los valores: basta para ver si llegó SAPISID.
        let names: Vec<&str> = cookie.split(';').filter_map(|kv| kv.trim().split('=').next()).take(40).collect();
        log::warn!("cookie sign-in rejected: {err:#}; cookie names: {names:?}");
    })?;
    if !e.api.sign_in(session) {
        log::warn!("the session couldn't be saved");
    }
    browse::account().await?.ok_or_else(|| anyhow::anyhow!("signed in, but YouTube Music shows no account"))
}

/// Sale: el motor olvida la sesión y la borra del vault (la app, del Llavero).
pub fn sign_out() {
    if let Ok(e) = engine() {
        e.api.sign_out();
    }
}

/// Google cerró la sesión desde la última vez que se preguntó (la revocó o expiró).
pub fn take_signed_out() -> bool {
    engine().is_ok_and(|e| e.api.take_signed_out())
}

/// Lo que cambió en el vault desde la última vez, para guardarlo en el Llavero: la clave
/// y su valor nuevo, o None si se borró.
pub fn take_vault_changes() -> Vec<(String, Option<Vec<u8>>)> {
    vault::take_changes()
}

#[cfg(test)]
mod tests {
    use super::*;

    // Las pruebas de la biblioteca nunca inician el motor (ver `dto::tests`).
    #[test]
    fn before_init_nothing_to_sign_out() {
        sign_out();
        assert!(!take_signed_out());
    }
}
