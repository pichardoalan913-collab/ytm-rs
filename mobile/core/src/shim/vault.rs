//! Sustituto de `src/vault.rs`: las credenciales (la sesión de Google) en memoria.
//!
//! La app las guarda en el Llavero de iOS: al arrancar las pasa con [`preload`] y, de
//! vez en cuando, recoge con [`take_changes`] lo que el motor guardó o borró (una cookie
//! que Google rotó, un cierre de sesión) para escribirlo allá. Nunca van a un archivo.

use std::collections::HashMap;
use std::path::Path;
use std::sync::{LazyLock, Mutex, MutexGuard};

#[derive(Default)]
struct Store {
    secrets: HashMap<String, Vec<u8>>,
    /// Lo que cambió desde el último [`take_changes`], en orden: la última vez que cambió
    /// cada clave; `None` es que se borró.
    changes: Vec<(String, Option<Vec<u8>>)>,
}

impl Store {
    fn changed(&mut self, name: &str, value: Option<Vec<u8>>) {
        self.changes.retain(|(k, _)| k != name);
        self.changes.push((name.to_owned(), value));
    }
}

fn store() -> MutexGuard<'static, Store> {
    static STORE: LazyLock<Mutex<Store>> = LazyLock::new(Mutex::default);
    STORE.lock().unwrap_or_else(|e| e.into_inner())
}

/// La credencial `name`, si hay una.
pub fn get(name: &str, _dir: &Path) -> Option<Vec<u8>> {
    store().secrets.get(name).cloned()
}

/// Guarda la credencial `name`.
pub fn set(name: &str, _dir: &Path, secret: &[u8]) -> anyhow::Result<()> {
    let mut s = store();
    s.secrets.insert(name.to_owned(), secret.to_vec());
    s.changed(name, Some(secret.to_vec()));
    Ok(())
}

/// Borra la credencial `name`.
pub fn delete(name: &str, _dir: &Path) {
    let mut s = store();
    s.secrets.remove(name);
    s.changed(name, None);
}

/// Las credenciales que la app tenía guardadas. No cuentan como cambios.
pub fn preload(entries: Vec<(String, Vec<u8>)>) {
    store().secrets.extend(entries);
}

/// Lo que se guardó o borró desde la última llamada, en orden; de una clave que cambió
/// varias veces, solo la última. `None` es que se borró.
pub fn take_changes() -> Vec<(String, Option<Vec<u8>>)> {
    std::mem::take(&mut store().changes)
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;

    /// El almacén es global: estas pruebas no corren a la vez, y de los cambios solo miran
    /// sus claves (las de `webmusic.rs` también guardan aquí). `ffi::tests` también lo usa.
    pub(crate) fn serial() -> MutexGuard<'static, ()> {
        static LOCK: Mutex<()> = Mutex::new(());
        LOCK.lock().unwrap_or_else(|e| e.into_inner())
    }

    fn changes_of(keys: &[&str]) -> Vec<(String, Option<Vec<u8>>)> {
        take_changes().into_iter().filter(|(k, _)| keys.contains(&k.as_str())).collect()
    }

    fn dir() -> &'static Path {
        Path::new("unused")
    }

    #[test]
    fn set_then_get() {
        let _serial = serial();
        set("vault-test-k", dir(), b"v").unwrap();
        assert_eq!(get("vault-test-k", dir()), Some(b"v".to_vec()));
        delete("vault-test-k", dir());
        assert_eq!(get("vault-test-k", dir()), None);
    }

    #[test]
    fn changes_keep_last_per_key() {
        let _serial = serial();
        let keys = ["vault-test-a", "vault-test-b"];
        set("vault-test-a", dir(), b"1").unwrap();
        set("vault-test-a", dir(), b"2").unwrap();
        delete("vault-test-b", dir());
        assert_eq!(changes_of(&keys), vec![("vault-test-a".into(), Some(b"2".to_vec())), ("vault-test-b".into(), None)]);
        assert!(changes_of(&keys).is_empty());
    }

    #[test]
    fn preload_is_not_a_change() {
        let _serial = serial();
        preload(vec![("vault-test-g".into(), b"x".to_vec())]);
        assert_eq!(get("vault-test-g", dir()), Some(b"x".to_vec()));
        assert!(changes_of(&["vault-test-g"]).is_empty());
    }
}
