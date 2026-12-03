//! El audio de una canción, descargado completo a la caché para reproducirlo desde el
//! archivo. La Tarea 3 lo completa; por ahora solo la caché vacía que el motor guarda.

use std::path::{Path, PathBuf};

/// La carpeta de la caché de audio y su límite.
pub struct AudioCache {
    dir: PathBuf,
    limit_bytes: u64,
}

impl AudioCache {
    pub fn new(dir: PathBuf, limit_bytes: u64) -> Self {
        Self { dir, limit_bytes }
    }

    pub fn dir(&self) -> &Path {
        &self.dir
    }

    pub fn limit_bytes(&self) -> u64 {
        self.limit_bytes
    }
}
