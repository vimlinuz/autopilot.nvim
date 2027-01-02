use crate::{Result, providers::Response};
use serde_json::Value;

pub struct Request {
    pub report_mode: bool,
    pub stream: bool,
    pub url: String,
    pub timeout: std::time::Duration,
    pub body: Value,
    pub headers: Vec<(&'static str, String)>,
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
            timeout: std::time::Duration::from_secs(if completion { 20 } else { 2 }),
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
    pub fn parse(&self, data: &str) -> Result<String> {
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
