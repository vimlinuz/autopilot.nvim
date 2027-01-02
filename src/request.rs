use crate::{Result, providers::Response};
use serde_json::Value;

pub struct Request {
    pub report_mode: bool,
    pub stream: bool,
    pub url: String,
    pub body: Value,
    pub headers: Vec<String>,
    pub markdown: bool,
    pub response: Response,
}

impl Request {
    pub fn new(input: &Value, url: String, body: Value, response: Response) -> Self {
        let completion = response != Response::Capabilities;
        Self {
            report_mode: completion && response.local() && input["report_mode"] == true,
            stream: completion && input["stream"] == true,
            url,
            body,
            headers: vec![],
            markdown: completion && input["filetype"] == "markdown",
            response,
        }
    }
}

pub(crate) fn unfence(text: &str) -> &str {
    let trimmed = text.trim_start();
    let Some((opening, rest)) = trimmed.split_once('\n') else {
        return text;
    };
    let Some(tag) = opening.strip_prefix("```") else {
        return text;
    };
    if tag.contains('`') || tag.trim().contains(char::is_whitespace) {
        return text;
    }
    if rest.trim_end() == "```" {
        return "";
    }
    let code = rest.trim_end().strip_suffix("\n```").unwrap_or(rest);
    if code.lines().any(|line| line.trim() == "```") {
        return text;
    }
    code
}

impl Request {
    pub fn parse(&self, raw: &str) -> Result<String> {
        let (data, status) = raw.rsplit_once('\x1e').ok_or("Invalid HTTP response")?;
        match status {
            "200" => {}
            "401" | "403" => return Err("Provider rejected credentials"),
            "404" => {
                return Err(if self.response.local() {
                    "Missing Ollama model. Run ollama pull for the configured model"
                } else {
                    "Model or endpoint not found"
                });
            }
            "429" => return Err("Provider rate limit reached"),
            _ => return Err("Provider rejected request. Check model and endpoint"),
        }
        let v: Value = serde_json::from_str(data).map_err(|_| "Invalid provider JSON")?;
        if matches!(
            self.response,
            Response::Fim | Response::TextFim | Response::MistralFim
        ) && v
            .pointer(self.response.pointer())
            .is_some_and(|text| text == "")
        {
            return Ok(String::new());
        }
        v.pointer(self.response.pointer())
            .and_then(Value::as_str)
            .filter(|s| !s.is_empty() && s.len() <= 16384 && !s.contains('\0'))
            .map(|s| s.replace("\r\n", "\n"))
            .map(|text| {
                if self.markdown {
                    text
                } else {
                    unfence(&text).to_owned()
                }
            })
            .filter(|text| !text.is_empty())
            .ok_or("Missing or oversized completion")
    }
}
