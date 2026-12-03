//! La puerta de la app al motor: una función de C que recibe un pedido en JSON y contesta
//! en JSON por un callback, cuando termina, desde el runtime del motor.
//!
//! ```text
//! pedido:    {"method": "search", "args": {"query": "titi"}}
//! respuesta: {"ok": <el DTO>}  o  {"err": "el motivo"}
//! ```
//!
//! Dart la llama con `dart:ffi` (`mobile/app/lib/engine/rust_engine.dart`) y recibe la
//! respuesta con un `NativeCallable.listener`, que se puede llamar desde cualquier hilo.
//! El texto de la respuesta es de Rust: Dart lo devuelve con [`ytm_free`] al leerlo.

use std::ffi::{CStr, CString, c_char};
use std::path::PathBuf;

use base64::Engine as _;
use base64::engine::general_purpose::STANDARD as BASE64;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::audio_file::{self, Prepared};
use crate::downloads::{self, ListKind};
use crate::dto::{CollectionDto, TrackDto};
use crate::engine::{self, engine, rt};
use crate::{browse, lyrics_api, session};

/// El callback de Dart: el número del pedido y la respuesta.
pub type Reply = extern "C" fn(id: i64, json: *mut c_char);

#[derive(Deserialize)]
struct Request {
    method: String,
    #[serde(default)]
    args: Value,
}

#[derive(Deserialize)]
struct InitArgs {
    data_dir: PathBuf,
    cache_dir: PathBuf,
    cache_limit_mb: u64,
    /// Lo guardado en el Llavero, en base64.
    #[serde(default)]
    vault: Vec<VaultEntry>,
    /// Idioma y país del teléfono, para los títulos de YouTube Music ("es", "DO").
    hl: Option<String>,
    gl: Option<String>,
}

#[derive(Deserialize)]
struct VaultEntry {
    key: String,
    value: String,
}

#[derive(Serialize)]
struct VaultChange {
    key: String,
    /// En base64; None si se borró.
    value: Option<String>,
}

#[derive(Debug, PartialEq, Serialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum PreparedDto {
    File { path: String, duration_ms: u64, loudness_db: Option<f32> },
    Unplayable { reason: String },
}

impl From<Prepared> for PreparedDto {
    fn from(p: Prepared) -> Self {
        match p {
            Prepared::File(f) => Self::File { path: f.path.to_string_lossy().into_owned(), duration_ms: f.duration_ms, loudness_db: f.loudness_db },
            Prepared::Unplayable(reason) => Self::Unplayable { reason },
        }
    }
}

/// Recibe un pedido y lo atiende en el runtime del motor; la respuesta llega a `reply`
/// con el mismo `id`. Un pedido que no se entiende se contesta antes de volver.
///
/// # Safety
///
/// `request` es un texto de C terminado en 0, válido mientras dura la llamada (se copia
/// antes de volver).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ytm_call(id: i64, request: *const c_char, reply: Reply) {
    let parsed = if request.is_null() {
        Err(anyhow::anyhow!("empty request"))
    } else {
        // SAFETY: lo garantiza quien llama.
        let text = unsafe { CStr::from_ptr(request) };
        std::str::from_utf8(text.to_bytes()).map_err(anyhow::Error::from).and_then(|t| serde_json::from_str::<Request>(t).map_err(anyhow::Error::from))
    };
    match parsed {
        Err(e) => answer(reply, id, Err(e)),
        Ok(r) => {
            rt().spawn(async move {
                // Un pánico en el pedido se contesta como error: la app no se queda esperando.
                let out = rt().spawn(dispatch(r.method, r.args)).await.unwrap_or_else(|e| Err(anyhow::anyhow!("the engine failed: {e}")));
                answer(reply, id, out);
            });
        }
    }
}

/// Devuelve un texto que dio [`ytm_call`].
///
/// # Safety
///
/// `json` es una respuesta de [`ytm_call`] que todavía no se devolvió, o null.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ytm_free(json: *mut c_char) {
    if !json.is_null() {
        // SAFETY: salió de `CString::into_raw` en `answer`.
        drop(unsafe { CString::from_raw(json) });
    }
}

fn answer(reply: Reply, id: i64, out: anyhow::Result<Value>) {
    let body = match out {
        Ok(v) => json!({ "ok": v }),
        Err(e) => json!({ "err": format!("{e:#}") }),
    };
    // serde_json escribe un 0 como \u0000: nunca hay uno dentro del texto.
    let text = CString::new(body.to_string()).unwrap_or_default();
    reply(id, text.into_raw());
}

/// Un argumento JSON con su tipo.
fn arg<T: serde::de::DeserializeOwned>(args: &Value, name: &str) -> anyhow::Result<T> {
    let v = args.get(name).cloned().ok_or_else(|| anyhow::anyhow!("missing `{name}`"))?;
    Ok(serde_json::from_value(v)?)
}

fn text_arg(args: &Value, name: &str) -> anyhow::Result<String> {
    args.get(name).and_then(Value::as_str).map(str::to_owned).ok_or_else(|| anyhow::anyhow!("missing `{name}`"))
}

fn init(a: InitArgs) -> anyhow::Result<()> {
    let vault = a.vault.into_iter().map(|e| -> anyhow::Result<(String, Vec<u8>)> { Ok((e.key, BASE64.decode(e.value)?)) }).collect::<anyhow::Result<Vec<_>>>()?;
    session::restore(vault);
    engine::init(a.data_dir, a.cache_dir, a.cache_limit_mb << 20)?;
    engine::set_locale(a.hl.as_deref(), a.gl.as_deref())
}

async fn dispatch(method: String, args: Value) -> anyhow::Result<Value> {
    Ok(match method.as_str() {
        "init" => {
            init(serde_json::from_value(args)?)?;
            Value::Null
        }
        "search" => serde_json::to_value(browse::search(&text_arg(&args, "query")?).await?)?,
        "home" => serde_json::to_value(browse::home().await?)?,
        "album" => serde_json::to_value(browse::album(&text_arg(&args, "id")?).await?)?,
        "playlist" => serde_json::to_value(browse::playlist(&text_arg(&args, "id")?).await?)?,
        "artist" => serde_json::to_value(browse::artist(&text_arg(&args, "id")?).await?)?,
        "radio" => serde_json::to_value(browse::radio(&text_arg(&args, "video_id")?).await?)?,
        "library" => serde_json::to_value(browse::library().await?)?,
        "liked_songs" => serde_json::to_value(browse::liked_songs().await?)?,
        "set_like" => {
            let like = args.get("like").and_then(Value::as_bool).ok_or_else(|| anyhow::anyhow!("missing `like`"))?;
            browse::set_like(&text_arg(&args, "video_id")?, like).await?;
            Value::Null
        }
        "prepare_audio" => {
            let keep: Vec<String> = args.get("keep").cloned().map(serde_json::from_value).transpose()?.unwrap_or_default();
            let keep: Vec<&str> = keep.iter().map(String::as_str).collect();
            serde_json::to_value(PreparedDto::from(audio_file::prepare(&text_arg(&args, "video_id")?, &keep).await?))?
        }
        "lyrics" => {
            let track: TrackDto = serde_json::from_value(args.get("track").cloned().unwrap_or_default())?;
            serde_json::to_value(lyrics_api::lyrics(&track).await?)?
        }
        "sign_in_with_cookie" => serde_json::to_value(session::sign_in_with_cookie(&text_arg(&args, "cookie")?).await?)?,
        "account" => serde_json::to_value(browse::account().await?)?,
        "sign_out" => {
            session::sign_out();
            Value::Null
        }
        "take_signed_out" => Value::Bool(session::take_signed_out()),
        "take_vault_changes" => {
            let changes: Vec<VaultChange> = session::take_vault_changes().into_iter().map(|(key, value)| VaultChange { key, value: value.map(|v| BASE64.encode(v)) }).collect();
            serde_json::to_value(changes)?
        }
        "clear_cache" => json!(engine()?.cache.clear()?),
        "download_track" => {
            let list: Option<String> = args.get("list").cloned().map(serde_json::from_value).transpose()?.flatten();
            serde_json::to_value(downloads::download_track(&arg::<TrackDto>(&args, "track")?, list.as_deref()).await?)?
        }
        "save_list" => {
            engine()?.downloads.save_list(&arg::<CollectionDto>(&args, "collection")?, arg::<ListKind>(&args, "kind")?)?;
            Value::Null
        }
        "downloads" => serde_json::to_value(engine()?.downloads.all())?,
        "downloaded_list" => serde_json::to_value(engine()?.downloads.list(&text_arg(&args, "id")?))?,
        "downloaded_ids" => serde_json::to_value(engine()?.downloads.ids())?,
        "delete_download" => json!(engine()?.downloads.delete_track(&text_arg(&args, "id")?)?),
        "delete_downloaded_list" => json!(engine()?.downloads.delete_list(&text_arg(&args, "id")?)?),
        "delete_all_downloads" => json!(engine()?.downloads.delete_all()?),
        "free_bytes" => json!(downloads::free_bytes(&engine()?.data_dir)),
        other => anyhow::bail!("unknown method `{other}`"),
    })
}

#[cfg(test)]
mod tests {
    use std::sync::Mutex;
    use std::time::{Duration, Instant};

    use super::*;

    static GOT: Mutex<Vec<(i64, Value)>> = Mutex::new(Vec::new());

    extern "C" fn record(id: i64, json: *mut c_char) {
        // SAFETY: es la respuesta de `ytm_call`, que se devuelve una sola vez.
        let text = unsafe { CStr::from_ptr(json) }.to_string_lossy().into_owned();
        unsafe { ytm_free(json) };
        GOT.lock().unwrap().push((id, serde_json::from_str(&text).unwrap()));
    }

    /// La respuesta al pedido `id`, esperándola hasta 5 s.
    fn reply_to(id: i64, request: &CStr) -> Value {
        // SAFETY: `request` es un texto de C válido durante la llamada.
        unsafe { ytm_call(id, request.as_ptr(), record) };
        let until = Instant::now() + Duration::from_secs(5);
        loop {
            {
                let mut got = GOT.lock().unwrap();
                if let Some(i) = got.iter().position(|(answered, _)| *answered == id) {
                    return got.remove(i).1;
                }
            }
            assert!(Instant::now() < until, "no answer to {id}");
            std::thread::sleep(Duration::from_millis(10));
        }
    }

    // Las pruebas de la biblioteca nunca inician el motor (ver `dto::tests`).
    #[test]
    fn answers_by_callback_with_the_same_id() {
        assert_eq!(reply_to(101, c"{\"method\": \"take_signed_out\"}"), json!({ "ok": false }));
    }

    #[test]
    fn engine_errors_come_back_as_err() {
        let v = reply_to(102, c"{\"method\": \"clear_cache\"}");
        assert_eq!(v["err"], "motor no iniciado");
    }

    #[test]
    fn unknown_method_and_bad_json_are_errors() {
        assert!(reply_to(103, c"{\"method\": \"nope\"}")["err"].as_str().unwrap().contains("nope"));
        assert!(reply_to(104, c"not json")["err"].is_string());
        assert!(reply_to(105, c"{\"method\": \"search\", \"args\": {}}")["err"].as_str().unwrap().contains("query"));
    }

    #[test]
    fn vault_changes_go_out_in_base64() {
        let _serial = crate::vault::tests::serial();
        crate::vault::set("ffi-test-key", std::path::Path::new("."), b"hola").unwrap();
        let v = reply_to(106, c"{\"method\": \"take_vault_changes\"}");
        let mine: Vec<&Value> = v["ok"].as_array().unwrap().iter().filter(|c| c["key"] == "ffi-test-key").collect();
        assert_eq!(mine, [&json!({ "key": "ffi-test-key", "value": "aG9sYQ==" })]);
    }

    #[test]
    fn dtos_go_out_as_the_app_reads_them() {
        let target = serde_json::to_value(crate::dto::TargetDto::Song { video_id: "v".into() }).unwrap();
        assert_eq!(target, json!({ "kind": "song", "video_id": "v" }));
        assert_eq!(serde_json::to_value(crate::dto::TargetDto::Other).unwrap(), json!({ "kind": "other" }));
        let p = PreparedDto::from(Prepared::Unplayable("no".into()));
        assert_eq!(serde_json::to_value(p).unwrap(), json!({ "kind": "unplayable", "reason": "no" }));
    }
}
