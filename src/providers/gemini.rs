use super::{Request, Response, Result};
use serde_json::{Value, json};

pub(super) fn prepare(input: &Value, model: &str, key: &str, prompt: &str) -> Result<Request> {
    if !model
        .bytes()
        .all(|b| b.is_ascii_alphanumeric() || b".-_".contains(&b))
    {
        return Err("Invalid Gemini model ID");
    }
    let body = json!({"contents":[{"parts":[{"text":prompt}]}]});
    let method = if input["stream"] == true {
        "streamGenerateContent?alt=sse"
    } else {
        "generateContent"
    };
    let url = format!("https://generativelanguage.googleapis.com/v1beta/models/{model}:{method}");
    let mut request = Request::new(input, url, body, Response::Gemini);
    request.headers.push(("x-goog-api-key", key.to_owned()));
    Ok(request)
}

pub(super) fn delta(event: &Value, mut append: impl FnMut(&Value)) {
    if let Some(parts) = event["candidates"][0]["content"]["parts"].as_array() {
        for part in parts {
            if part["thought"] != true {
                append(&part["text"]);
            }
        }
    }
}
