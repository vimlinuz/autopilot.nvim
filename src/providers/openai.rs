use super::{Request, Response, Result};
use serde_json::{Value, json};

pub(super) fn prepare(
    input: &Value,
    provider: &str,
    model: &str,
    key: &str,
    prompt: &str,
) -> Result<Request> {
    let fim = input["mode"] == "fim";
    let url = match provider {
        "mistral" if fim => "https://api.mistral.ai/v1/fim/completions",
        "mistral" => "https://api.mistral.ai/v1/chat/completions",
        "deepseek" if fim => "https://api.deepseek.com/beta/completions",
        "deepseek" => "https://api.deepseek.com/chat/completions",
        "openai" => "https://api.openai.com/v1/chat/completions",
        "groq" => "https://api.groq.com/openai/v1/chat/completions",
        "openrouter" => "https://openrouter.ai/api/v1/chat/completions",
        "opencode" => "https://opencode.ai/inference/openai/v1/chat/completions",
        "opencode-go" => "https://opencode.ai/inference/go/openai/v1/chat/completions",
        "custom" => input["endpoint"]
            .as_str()
            .filter(|s| {
                s.starts_with("https://")
                    || s.strip_prefix("http://127.0.0.1:")
                        .and_then(|x| x.split('/').next())
                        .is_some_and(|p| p.parse::<u16>().is_ok())
            })
            .ok_or("Set a custom HTTPS endpoint or HTTP loopback port")?,
        _ => return Err("Unknown provider"),
    };
    let (body, response) = if fim {
        let body = json!({
            "model": model, "prompt": prompt,
            "suffix": input["suffix"].as_str().unwrap_or_default(),
            "max_tokens": 64, "temperature": 0
        });
        (
            body,
            if provider == "mistral" {
                Response::MistralFim
            } else {
                Response::TextFim
            },
        )
    } else {
        let body = json!({"model":model,"messages":[{"role":"user","content":prompt}]});
        (body, Response::OpenAi)
    };
    let mut request = Request::new(input, url.into(), body, response);
    request
        .headers
        .push(("Authorization", format!("Bearer {key}")));
    Ok(request)
}

pub(super) fn delta(event: &Value, mut append: impl FnMut(&Value)) {
    append(&event["choices"][0]["delta"]["content"]);
}
