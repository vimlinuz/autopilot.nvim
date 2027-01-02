use super::{Request, Response};
use serde_json::{Value, json};

pub(super) fn prepare(input: &Value, model: &str, key: &str, prompt: &str) -> Request {
    let body =
        json!({"model":model,"messages":[{"role":"user","content":prompt}],"max_tokens":256});
    let mut request = Request::new(
        input,
        "https://api.anthropic.com/v1/messages".into(),
        body,
        Response::Anthropic,
    );
    request.headers.push(("x-api-key", key.to_owned()));
    request
        .headers
        .push(("anthropic-version", "2023-06-01".into()));

    request
}

pub(super) fn delta(event: &Value, mut append: impl FnMut(&Value)) {
    if event["delta"]["type"] == "text_delta" {
        append(&event["delta"]["text"]);
    }
}
