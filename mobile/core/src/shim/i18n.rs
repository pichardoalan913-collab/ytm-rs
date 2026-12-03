//! Sustituto de `src/i18n.rs`. La app de iPhone pone sus propios textos en español
//! (`mobile/app/lib/ui/strings.dart`) y nunca muestra los mensajes del motor, así que aquí
//! un mensaje es su id. Solo los nombres de idiomas se toman del inglés de ytm-rs.

/// Los nombres de idiomas en inglés, de los textos de ytm-rs.
const CONTENT_LOCALES: &str = include_str!("../../../../locales/en-US/content-locales.ftl");

/// El mensaje `id`: el id mismo.
pub fn text(id: &'static str) -> &'static str {
    id
}

/// El mensaje `id` con sus variables: `"id {nombre=valor, …}"`.
pub fn format(id: &'static str, args: &[(&'static str, String)]) -> String {
    let args: Vec<String> = args.iter().map(|(k, v)| format!("{k}={v}")).collect();
    format!("{id} {{{}}}", args.join(", "))
}

/// Para `tr!`: el valor de una variable.
pub fn arg(v: impl std::fmt::Display) -> String {
    v.to_string()
}

/// El nombre en inglés del idioma `code` ("ja" → "Japanese"), o el código si no está.
pub fn content_language_name(code: &str) -> String {
    let key = format!("content-language-{} =", code.to_ascii_lowercase());
    CONTENT_LOCALES.lines().find_map(|line| line.strip_prefix(key.as_str())).map_or_else(|| code.to_owned(), |name| name.trim().to_owned())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn messages_are_their_ids() {
        assert_eq!(crate::tr!("backend-signed-out"), "backend-signed-out");
        assert_eq!(crate::tr!("status-songs", count = 3), "status-songs {count=3}");
        assert_eq!(crate::tr!("backend-http-status-message", status = 403, message = "no"), "backend-http-status-message {status=403, message=no}");
    }

    #[test]
    fn language_names_are_english() {
        assert_eq!(content_language_name("ja"), "Japanese");
        assert_eq!(content_language_name("en"), "English (US)");
        assert_eq!(content_language_name("en-GB"), "English (UK)");
        assert_eq!(content_language_name("xx"), "xx");
    }
}
