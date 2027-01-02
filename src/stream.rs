use crate::{Result, providers::Response, request::Request};
use serde_json::Value;
use std::time::{Duration, Instant};

#[derive(Default)]
pub struct Stream {
    text: String,
    last: Option<Instant>,
    shown: String,
    data: String,
    pub received: bool,
    received_text: bool,
}

impl Stream {
    pub fn line(&mut self, line: &str, request: &Request, progress: impl Fn(String)) -> Result<()> {
        let line = line.trim_end_matches(['\r', '\n']);
        let event;
        let payload = if request.response.local() {
            if line.is_empty() {
                return Ok(());
            }
            line
        } else {
            if let Some(data) = line.strip_prefix("data:") {
                self.data.push_str(data);
                self.data.push('\n');
            }
            if !line.is_empty() || self.data.is_empty() {
                return Ok(());
            }
            event = std::mem::take(&mut self.data);
            if event.trim() == "[DONE]" {
                return Ok(());
            }
            &event
        };
        let v: Value = serde_json::from_str(payload).map_err(|_| "Invalid provider JSON")?;
        self.received = true;
        if !v["error"].is_null() || v["type"] == "error" {
            return Err("Provider stream failed");
        }
        self.received_text |= match request.response {
            Response::TextFim => v
                .pointer(request.response.pointer())
                .is_some_and(Value::is_string),
            Response::MistralFim => v["choices"][0]["delta"]["content"].is_string(),
            _ => false,
        };
        let old = self.text.len();
        request.response.append(&v, &mut self.text);
        self.update(old, request.markdown, progress)
    }

    pub fn delta(&mut self, delta: &str, markdown: bool, progress: impl Fn(String)) -> Result<()> {
        let old = self.text.len();
        self.text.push_str(delta);
        self.update(old, markdown, progress)
    }

    fn update(&mut self, old: usize, markdown: bool, progress: impl Fn(String)) -> Result<()> {
        if self.text.len() > 16384 || self.text.contains('\0') {
            return Err("Missing or oversized completion");
        }
        if self.text.len() != old
            && self
                .last
                .is_none_or(|t| t.elapsed() >= Duration::from_millis(50))
        {
            let text = self.preview(markdown);
            if !text.trim().is_empty() && self.shown != text {
                self.shown.clone_from(&text);
                progress(text);
                self.last = Some(Instant::now());
            }
        }
        Ok(())
    }

    fn preview(&self, markdown: bool) -> String {
        let text = self.text.trim_end_matches('\r').replace("\r\n", "\n");
        if markdown {
            return text;
        }
        let start = text.trim_start();
        if !start.contains('\n') && (start.starts_with("```") || "```".starts_with(start)) {
            return String::new();
        }
        if start.starts_with("```")
            && let Some((_, body)) = start.split_once('\n')
        {
            let mut offset = 0;
            for line in body.split_inclusive('\n') {
                if line.trim_start().starts_with("```") {
                    return body[..offset]
                        .strip_suffix('\n')
                        .unwrap_or(&body[..offset])
                        .to_owned();
                }
                offset += line.len();
            }
            let code = body;
            let tail = code.rsplit('\n').next().unwrap();
            if matches!(tail.trim(), "`" | "``") {
                return code[..code.len() - tail.len()]
                    .trim_end_matches('\n')
                    .to_owned();
            }
            return code.to_owned();
        }
        text
    }

    pub fn finish(&self, request: &Request) -> Result<String> {
        let text = self.preview(request.markdown);
        if text.trim().is_empty() && request.response != Response::Fim && !self.received_text {
            return Err("Missing or oversized completion");
        }
        Ok(text)
    }
}
