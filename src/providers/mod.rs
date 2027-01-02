mod anthropic;
mod gemini;
mod ollama;
mod openai;

use crate::{
    Result,
    prompt::{chat_prompt, fim_prompt},
    request::Request,
};
use serde_json::{Value, json};
use std::collections::HashMap;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Response {
    Capabilities,
    OllamaChat,
    Fim,
    OpenAi,
    TextFim,
    MistralFim,
    Anthropic,
    Gemini,
}

impl Response {
    pub fn local(self) -> bool {
        matches!(self, Self::Capabilities | Self::OllamaChat | Self::Fim)
    }

    pub fn pointer(self) -> &'static str {
        match self {
            Self::Capabilities => "/capabilities",
            Self::OllamaChat => "/message/content",
            Self::Fim => "/response",
            Self::TextFim => "/choices/0/text",
            Self::OpenAi | Self::MistralFim => "/choices/0/message/content",
            Self::Anthropic => "/content/0/text",
            Self::Gemini => "/candidates/0/content/parts/0/text",
        }
    }

    pub fn append(self, event: &Value, text: &mut String) {
        let mut append = |value: &Value| {
            if let Some(chunk) = value.as_str() {
                text.push_str(chunk);
            }
        };
        match self {
            Self::OpenAi | Self::MistralFim => openai::delta(event, append),
            Self::Anthropic => anthropic::delta(event, append),
            Self::Gemini => gemini::delta(event, append),
            _ => {
                if let Some(value) = event.pointer(self.pointer()) {
                    append(value);
                }
            }
        }
    }
}

fn generation_options(provider: &str, input: &Value, body: &mut Value) -> Result<()> {
    let Some(options) = input.get("options") else {
        return Ok(());
    };
    for (name, value) in options.as_object().ok_or("Invalid generation options")? {
        let field = match (provider, name.as_str()) {
            ("gemini", "top_p") => "topP",
            ("gemini", "top_k") => "topK",
            ("gemini", "max_output_tokens") => "maxOutputTokens",
            ("gemini", "stop") => "stopSequences",
            ("anthropic", "stop") => "stop_sequences",
            ("ollama", "num_predict")
            | ("ollama" | "anthropic" | "openrouter", "top_k")
            | (
                "anthropic" | "openrouter" | "mistral" | "deepseek" | "opencode" | "opencode-go"
                | "custom",
                "max_tokens",
            )
            | ("openai" | "groq", "max_completion_tokens")
            | (_, "temperature" | "top_p" | "stop") => name,
            _ => return Err("Unsupported generation option"),
        };
        match provider {
            "ollama" => body["options"][field] = value.clone(),
            "gemini" => body["generationConfig"][field] = value.clone(),
            _ => body[field] = value.clone(),
        }
    }
    Ok(())
}

fn add_fim_stop(input: &Value, options: &mut Value) -> Result<()> {
    let next = input["suffix"].as_str().and_then(|s| s.chars().next());
    if let Some(close @ (')' | ']' | '}')) = next {
        let stops = &mut options["stop"];
        if stops.is_null() {
            *stops = json!([]);
        }
        let stops = stops.as_array_mut().ok_or("Invalid stop sequences")?;
        let close = json!(close);
        if !stops.contains(&close) {
            stops.push(close);
        }
    }
    Ok(())
}

pub fn prepare(input: &Value, modes: &HashMap<String, bool>) -> Result<Request> {
    let provider = input["provider"].as_str().unwrap_or_default();
    let model = input["model"]
        .as_str()
        .filter(|s| !s.trim().is_empty())
        .ok_or("Specify a model")?;

    if provider == "ollama" {
        return ollama::prepare(input, model, modes);
    }
    match input.get("mode").and_then(Value::as_str).unwrap_or("auto") {
        "chat" | "auto" => (),
        "fim" if matches!(provider, "custom" | "mistral" | "deepseek") => (),
        "fim" => {
            return Err("FIM requires Ollama, Mistral, DeepSeek or a compatible custom endpoint");
        }
        _ => return Err("Unknown completion mode"),
    };
    if matches!(provider, "opencode" | "opencode-go")
        && (model == "big-pickle" || model.ends_with("-free"))
    {
        return Err("Free chat models require the OpenCode client");
    }
    let key = input["key"].as_str().unwrap_or_default();
    if key.is_empty() || !key.bytes().all(|c| c.is_ascii_graphic()) {
        return Err("Missing or invalid API key for selected provider");
    }

    let prompt = if input["mode"] == "fim" {
        fim_prompt(input)
    } else {
        chat_prompt(input, input["filetype"].as_str().unwrap_or_default())
    };
    let mut request = match provider {
        "anthropic" => anthropic::prepare(input, model, key, &prompt),
        "gemini" => gemini::prepare(input, model, key, &prompt)?,
        _ => openai::prepare(input, provider, model, key, &prompt)?,
    };
    generation_options(provider, input, &mut request.body)?;
    if input["mode"] == "fim" {
        add_fim_stop(input, &mut request.body)?;
    }
    if request.url.chars().any(char::is_control) || request.url.contains('@') {
        return Err("Invalid endpoint");
    }
    if request.response != Response::Gemini && request.stream {
        request.body["stream"] = json!(true);
    }
    Ok(request)
}

#[cfg(test)]
mod tests;
