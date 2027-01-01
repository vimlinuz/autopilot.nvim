use serde_json::{Value, json};
use std::{
    io::{self, BufRead, Read, Write},
    process::{Child, Command, Stdio},
    sync::mpsc,
    thread,
};

type Result<T> = std::result::Result<T, &'static str>;
const UNAVAILABLE: &str = "Ollama unavailable. Start ollama serve and check the local model";

struct Request {
    url: String,
    body: Value,
    headers: Vec<String>,
    local: bool,
    markdown: bool,
    pointer: &'static str,
}

fn prepare(input: &Value) -> Result<Request> {
    let provider = input["provider"].as_str().unwrap_or_default();
    let fim = match input.get("mode").and_then(Value::as_str).unwrap_or("chat") {
        "chat" => false,
        "fim" if provider == "ollama" => true,
        "fim" => return Err("FIM requires Ollama"),
        _ => return Err("Unknown completion mode"),
    };
    let model = input["model"]
        .as_str()
        .filter(|s| !s.trim().is_empty())
        .ok_or("Specify a model")?;
    let filetype = input["filetype"].as_str().unwrap_or_default();
    let markdown = filetype == "markdown";
    let instruction = if markdown {
        "Continue the Markdown document at <cursor>. Match the surrounding language, style and formatting. Return only a short insertion, including any necessary leading space, without repeating context or adding commentary.".to_owned()
    } else {
        format!(
            "Return only the missing code at <cursor>. Filetype: {filetype}. Continue directly from the preceding characters. Preserve necessary whitespace. Do not repeat context or include Markdown fences or explanations."
        )
    };
    let prompt = format!(
        "{instruction}\n{}<cursor>{}",
        input["prefix"].as_str().unwrap_or_default(),
        input["suffix"].as_str().unwrap_or_default()
    );
    let messages = json!([{"role":"user","content":prompt}]);
    let local = provider == "ollama";
    let key = input["key"].as_str().unwrap_or_default();
    if !local && (key.is_empty() || !key.bytes().all(|c| c.is_ascii_graphic())) {
        return Err("Missing or invalid API key for selected provider");
    }
    let mut headers = vec![];
    let mut body = json!({"model":model,"messages":messages});
    let mut pointer = "/choices/0/message/content";
    let url: String = match provider {
        "ollama" => {
            if model.to_ascii_lowercase().contains("cloud") {
                return Err("Select a local Ollama model");
            }
            body["stream"] = json!(false);
            body["think"] = json!(false);
            if fim {
                // Ollama templates such as Qwen's select FIM only for a nonempty suffix.
                let suffix = input["suffix"]
                    .as_str()
                    .filter(|s| !s.is_empty())
                    .unwrap_or("\n");
                body = json!({
                    "model": model, "prompt": input["prefix"].as_str().unwrap_or_default(),
                    "suffix": suffix, "stream": false, "think": false,
                    "options": {"temperature": 0, "num_predict": 64}
                });
                if let Some(close @ (')' | ']' | '}')) = suffix.chars().next() {
                    body["options"]["stop"] = json!([close]);
                }
                pointer = "/response";
                "http://127.0.0.1:11434/api/generate".into()
            } else {
                pointer = "/message/content";
                "http://127.0.0.1:11434/api/chat".into()
            }
        }
        "anthropic" => {
            headers.push(format!("x-api-key: {key}"));
            headers.push("anthropic-version: 2023-06-01".into());
            body["max_tokens"] = json!(256);
            pointer = "/content/0/text";
            "https://api.anthropic.com/v1/messages".into()
        }
        "gemini" => {
            if !model
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b".-_".contains(&b))
            {
                return Err("Invalid Gemini model ID");
            }
            headers.push(format!("x-goog-api-key: {key}"));
            body = json!({"contents":[{"parts":[{"text":prompt}]}]});
            pointer = "/candidates/0/content/parts/0/text";
            format!(
                "https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
            )
        }
        _ => {
            headers.push(format!("Authorization: Bearer {key}"));
            match provider {
                "openai" => "https://api.openai.com/v1/chat/completions",
                "groq" => "https://api.groq.com/openai/v1/chat/completions",
                "openrouter" => "https://openrouter.ai/api/v1/chat/completions",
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
            }
            .into()
        }
    };
    if url.chars().any(char::is_control) || url.contains('@') {
        return Err("Invalid endpoint");
    }
    Ok(Request {
        url,
        body,
        headers,
        local,
        markdown,
        pointer,
    })
}

// Curl config syntax requires quoting backslashes and double quotes.
fn quote(value: &str) -> String {
    format!("\"{}\"", value.replace('\\', "\\\\").replace('"', "\\\""))
}

fn unfence(text: &str) -> &str {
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
    fn start(&self) -> Result<Child> {
        let mut command = Command::new("curl");
        // Keep unrelated credentials out of child environments even outside Neovim.
        command.env_clear();
        for var in ["PATH", "SSL_CERT_FILE"] {
            if let Some(value) = std::env::var_os(var) {
                command.env(var, value);
            }
        }
        command.args([
            "-q",
            "--silent",
            "--globoff",
            "--proto",
            "=http,https",
            "--max-time",
            "20",
            "--max-filesize",
            "1048576",
            "--write-out",
            "\n%{http_code}",
            "--header",
            "Content-Type: application/json",
            "--config",
            "-",
        ]);
        if self.local || self.url.starts_with("http://127.0.0.1:") {
            command.args(["--noproxy", "*"]);
        }
        let mut child = command
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|_| "Cannot start curl")?;
        let mut config = format!("url = {}\n", quote(&self.url));
        for header in &self.headers {
            config.push_str(&format!("header = {}\n", quote(header)));
        }
        config.push_str(&format!(
            "data-binary = {}\n",
            quote(&self.body.to_string())
        ));
        if child
            .stdin
            .take()
            .unwrap()
            .write_all(config.as_bytes())
            .is_err()
        {
            stop(child);
            return Err("Cannot write request");
        }
        Ok(child)
    }

    fn parse(&self, raw: &str) -> Result<String> {
        let (data, status) = raw.rsplit_once('\n').ok_or("Invalid HTTP response")?;
        match status {
            "200" => {}
            "401" | "403" => return Err("Provider rejected credentials"),
            "404" => {
                return Err(if self.local {
                    "Missing Ollama model. Run ollama pull for the configured model"
                } else {
                    "Model or endpoint not found"
                });
            }
            "429" => return Err("Provider rate limit reached"),
            _ => return Err("Provider rejected request. Check model and endpoint"),
        }
        let v: Value = serde_json::from_str(data).map_err(|_| "Invalid provider JSON")?;
        if self.pointer == "/response" && v["response"] == "" {
            return Ok(String::new());
        }
        v.pointer(self.pointer)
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

fn stop(mut child: Child) {
    let _ = child.kill();
    let _ = child.wait();
}

enum Event {
    Input(Value),
    Finished(u64, String),
    Exit,
}

fn main() {
    let (tx, rx) = mpsc::channel();
    let stdin_tx = tx.clone();
    thread::spawn(move || {
        for line in io::stdin()
            .lock()
            .lines()
            .map_while(std::result::Result::ok)
        {
            if let Ok(value) = serde_json::from_str(&line)
                && stdin_tx.send(Event::Input(value)).is_err()
            {
                return;
            }
        }
        let _ = stdin_tx.send(Event::Exit);
    });
    let mut active: Option<(u64, Child, Request)> = None;
    for event in rx {
        let (id, result) = match event {
            Event::Exit => break,
            Event::Input(input) => {
                if let Some(cancel) = input["cancel"].as_u64() {
                    if active.as_ref().is_some_and(|a| a.0 == cancel)
                        && let Some((_, child, _)) = active.take()
                    {
                        stop(child);
                    }
                    continue;
                }
                let Some(id) = input["id"].as_u64() else {
                    continue;
                };
                if let Some((_, child, _)) = active.take() {
                    stop(child)
                }
                match prepare(&input).and_then(|r| Ok((r.start()?, r))) {
                    Ok((mut child, request)) => {
                        let mut stdout = child.stdout.take().unwrap();
                        let completed = tx.clone();
                        thread::spawn(move || {
                            let mut raw = String::new();
                            let _ = stdout.read_to_string(&mut raw);
                            let _ = completed.send(Event::Finished(id, raw));
                        });
                        active = Some((id, child, request));
                        continue;
                    }
                    Err(e) => (id, Err(e)),
                }
            }
            Event::Finished(id, raw) => {
                if active.as_ref().map(|a| a.0) != Some(id) {
                    continue;
                }
                let (_, mut child, r) = active.take().unwrap();
                let result = if child.wait().is_ok_and(|s| s.success()) {
                    r.parse(&raw)
                } else {
                    Err(if r.local {
                        UNAVAILABLE
                    } else {
                        "Provider connection failed or timed out"
                    })
                };
                (id, result)
            }
        };
        let reply = match result {
            Ok(text) => json!({"id":id,"text":text}),
            Err(error) => json!({"id":id,"error":error}),
        };
        println!("{reply}");
    }
    if let Some((_, child, _)) = active {
        stop(child)
    }
}
