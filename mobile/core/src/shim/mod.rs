//! Sustitutos de lo que el motor de ytm-rs pide del resto de la app de escritorio.
//!
//! Cada uno tiene la firma exacta que el motor ya usa. Los tipos de datos y las funciones
//! puras se copian tal cual (`tests/shim_drift.rs` avisa si cambian en ytm-rs); lo demás
//! es un sustituto mínimo: sin Tor ni proxies, sin QuickJS, sin Turnstile, y la sesión en
//! memoria para que la app la guarde en el Llavero de iOS.

pub mod backend;
pub mod i18n;
pub mod jsc;
pub mod link;
pub mod proxy;
pub mod turnstile;
pub mod vault;
pub mod video;
