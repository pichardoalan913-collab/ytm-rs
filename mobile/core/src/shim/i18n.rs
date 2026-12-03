//! Sustituto de `src/i18n.rs`: los mensajes del motor en inglés, de `locales/en-US`, como
//! los da ytm-rs con la interfaz en inglés.
//!
//! La app de iPhone pone sus propios textos en español (`mobile/app/lib/ui/strings.dart`)
//! y no muestra estos; sirven para los registros y para que las pruebas del motor que
//! revisan un texto pasen igual que en ytm-rs. Lee lo poco de Fluent que esos mensajes
//! usan: `{ $variable }` y la elección por número (`[one]` / `*[other]`). Un mensaje que
//! no está aquí es su id.

use std::collections::HashMap;
use std::sync::{LazyLock, Mutex};

/// Los archivos de `locales/en-US` con los mensajes que piden los archivos del motor.
const SOURCES: [&str; 4] = [
    include_str!("../../../../locales/en-US/details.ftl"),
    include_str!("../../../../locales/en-US/status-details.ftl"),
    include_str!("../../../../locales/en-US/player.ftl"),
    include_str!("../../../../locales/en-US/content-locales.ftl"),
];

/// El mensaje `id` como está escrito, sin rellenar: su primera línea y las que siguen con
/// sangría (o la llave que cierra una elección).
fn source(id: &str) -> Option<String> {
    for src in SOURCES {
        let mut lines = src.lines();
        while let Some(line) = lines.next() {
            let Some(first) = line.strip_prefix(id).and_then(|rest| rest.trim_start().strip_prefix('=')) else { continue };
            let mut value = first.trim().to_owned();
            for more in lines.by_ref() {
                let continues = (more.starts_with([' ', '\t']) && !more.trim_start().starts_with('.')) || more.starts_with('}');
                if !continues {
                    break;
                }
                value.push('\n');
                value.push_str(more.trim());
            }
            return Some(value);
        }
    }
    None
}

/// Cuánto mide la expresión entre llaves al principio de `s` (que empieza con `{`).
fn placeable_len(s: &str) -> Option<usize> {
    let mut depth = 0;
    for (i, c) in s.char_indices() {
        match c {
            '{' => depth += 1,
            '}' => {
                depth -= 1;
                if depth == 0 {
                    return Some(i + 1);
                }
            }
            _ => {}
        }
    }
    None
}

fn arg_value<'a>(name: &str, args: &'a [(&'static str, String)]) -> Option<&'a str> {
    args.iter().find(|(k, _)| *k == name).map(|(_, v)| v.as_str())
}

/// Una expresión entre llaves: una variable, un texto entre comillas o una elección.
fn expression(e: &str, args: &[(&'static str, String)]) -> String {
    if let Some((selector, variants)) = e.split_once("->") {
        let value = selector.trim().strip_prefix('$').and_then(|name| arg_value(name, args)).unwrap_or_default();
        // Las reglas del inglés: "one" es exactamente 1.
        let category = if value.trim() == "1" { "one" } else { "other" };
        let (mut chosen, mut default) = (None, None);
        for line in variants.lines().map(str::trim) {
            let (is_default, line) = line.strip_prefix('*').map_or((false, line), |l| (true, l));
            let Some((key, text)) = line.strip_prefix('[').and_then(|l| l.split_once(']')) else { continue };
            if is_default {
                default = Some(text.trim());
            }
            if chosen.is_none() && (key == value || key == category) {
                chosen = Some(text.trim());
            }
        }
        return render(chosen.or(default).unwrap_or_default(), args);
    }
    if let Some(name) = e.strip_prefix('$') {
        return arg_value(name, args).unwrap_or(e).to_owned();
    }
    if let Some(literal) = e.strip_prefix('"').and_then(|l| l.strip_suffix('"')) {
        return literal.to_owned();
    }
    format!("{{{e}}}")
}

/// Un mensaje con sus variables rellenas.
fn render(value: &str, args: &[(&'static str, String)]) -> String {
    let (mut out, mut rest) = (String::new(), value);
    while let Some(open) = rest.find('{') {
        out.push_str(&rest[..open]);
        let Some(len) = placeable_len(&rest[open..]) else {
            out.push_str(&rest[open..]);
            return out;
        };
        out.push_str(&expression(rest[open + 1..open + len - 1].trim(), args));
        rest = &rest[open + len..];
    }
    out.push_str(rest);
    out
}

/// El mensaje `id`. Cada uno se arma una vez y se guarda.
pub fn text(id: &'static str) -> &'static str {
    static KEPT: LazyLock<Mutex<HashMap<&'static str, &'static str>>> = LazyLock::new(Mutex::default);
    let mut kept = KEPT.lock().unwrap_or_else(|e| e.into_inner());
    *kept.entry(id).or_insert_with(|| source(id).map_or(id, |v| -> &'static str { Box::leak(render(&v, &[]).into_boxed_str()) }))
}

/// El mensaje `id` con sus variables. Uno que no está aquí: `"id {nombre=valor, …}"`.
pub fn format(id: &'static str, args: &[(&'static str, String)]) -> String {
    source(id).map_or_else(
        || {
            let args: Vec<String> = args.iter().map(|(k, v)| format!("{k}={v}")).collect();
            format!("{id} {{{}}}", args.join(", "))
        },
        |v| render(&v, args),
    )
}

/// Para `tr!`: el valor de una variable.
pub fn arg(v: impl std::fmt::Display) -> String {
    v.to_string()
}

/// El nombre en inglés del idioma `code` ("ja" → "Japanese"), o el código si no está.
pub fn content_language_name(code: &str) -> String {
    source(&format!("content-language-{}", code.to_ascii_lowercase())).map_or_else(|| code.to_owned(), |v| render(&v, &[]))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn messages_are_english() {
        assert_eq!(crate::tr!("backend-signed-out"), "YouTube Music signed this session out; sign in again");
        assert_eq!(crate::tr!("backend-http-status-message", status = 403, message = "no"), "YouTube Music returned HTTP 403: no");
    }

    #[test]
    fn plurals_pick_one_or_other() {
        assert_eq!(crate::tr!("status-songs", count = 1), "1 song");
        assert_eq!(crate::tr!("status-songs", count = 1046), "1046 songs");
        assert_eq!(crate::tr!("status-episodes", count = 0), "0 episodes");
    }

    #[test]
    fn unknown_messages_are_their_ids() {
        assert_eq!(text("no-such-message"), "no-such-message");
        assert_eq!(format("no-such-message", &[("a", "1".into())]), "no-such-message {a=1}");
    }

    #[test]
    fn a_longer_id_is_another_message() {
        assert_eq!(crate::tr!("backend-http-status", status = 500), "YouTube Music returned HTTP 500");
    }

    #[test]
    fn language_names_are_english() {
        assert_eq!(content_language_name("ja"), "Japanese");
        assert_eq!(content_language_name("en"), "English (US)");
        assert_eq!(content_language_name("en-GB"), "English (UK)");
        assert_eq!(content_language_name("xx"), "xx");
    }
}
