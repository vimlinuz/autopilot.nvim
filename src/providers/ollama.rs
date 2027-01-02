use super::{Request, Response, Result, chat_prompt, generation_options};
use serde_json::{Value, json};

use std::collections::HashMap;

pub(super) fn prepare(
    input: &Value,
    model: &str,
    modes: &HashMap<String, bool>,
) -> Result<Request> {
    if model.to_ascii_lowercase().contains("cloud") {
        return Err("Select a local Ollama model");
    }
    let fim = match input.get("mode").and_then(Value::as_str).unwrap_or("auto") {
        "auto" => match modes.get(model) {
            Some(&supported) => supported,
            None => {
                return Ok(Request::new(
                    input,
                    "http://127.0.0.1:11434/api/show".into(),
                    json!({"model":model}),
                    Response::Capabilities,
                ));
            }
        },
        "chat" => false,
        "fim" => true,
        _ => return Err("Unknown completion mode"),
    };
    let (url, mut body, response) = if fim {
        // Ollama templates such as Qwen's select FIM only for a nonempty suffix.
        let suffix = input["suffix"]
            .as_str()
            .filter(|s| !s.is_empty())
            .unwrap_or("\n");
        let hint = input["fim_hint"].as_str().unwrap_or_default();
        let prefix = input["prefix"].as_str().unwrap_or_default();
        let body = json!({
            "model": model, "prompt": format!("{hint}{prefix}"),
            "suffix": suffix, "think": false,
            "options": {"temperature": 0, "num_predict": 64}
        });
        ("http://127.0.0.1:11434/api/generate", body, Response::Fim)
    } else {
        let prompt = chat_prompt(input, input["filetype"].as_str().unwrap_or_default());
        (
            "http://127.0.0.1:11434/api/chat",
            json!({"model":model,"messages":[{"role":"user","content":prompt}],"think":false}),
            Response::OllamaChat,
        )
    };
    generation_options("ollama", input, &mut body)?;
    if fim {
        let suffix = body["suffix"].as_str().unwrap();
        if let Some(close @ (')' | ']' | '}')) = suffix.chars().next() {
            let stops = &mut body["options"]["stop"];
            if stops.is_null() {
                *stops = json!([]);
            }
            let stops = stops.as_array_mut().ok_or("Invalid stop sequences")?;
            let close = json!(close);
            if !stops.contains(&close) {
                stops.push(close);
            }
        }
    }
    body["stream"] = json!(input["stream"] == true);
    Ok(Request::new(input, url.into(), body, response))
}
