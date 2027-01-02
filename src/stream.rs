use super::{Event, Result};
use serde_json::Value;
use std::{
    sync::mpsc::Sender,
    time::{Duration, Instant},
};

#[derive(Default)]
pub struct Stream {
    text: String,
    last: Option<Instant>,
    shown: String,
    data: String,
    pub received: bool,
}

impl Stream {
    pub fn line(
        &mut self,
        line: &str,
        request: &super::Request,
        id: u64,
        tx: &Sender<Event>,
    ) -> Result<()> {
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
        let old = self.text.len();
        request.response.append(&v, &mut self.text);
        if self.text.len() > 16384 || self.text.contains('\0') {
            return Err("Missing or oversized completion");
        }
        if self.text.len() != old
            && self
                .last
                .is_none_or(|t| t.elapsed() >= Duration::from_millis(50))
        {
            let text = self.preview(request.markdown);
            if !text.trim().is_empty() && self.shown != text {
                self.shown.clone_from(&text);
                let _ = tx.send(Event::Progress(id, text));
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

    pub fn finish(&self, request: &super::Request) -> Result<String> {
        let text = self.preview(request.markdown);
        if text.trim().is_empty() && request.response != super::Response::Fim {
            return Err("Missing or oversized completion");
        }
        Ok(text)
    }
}
