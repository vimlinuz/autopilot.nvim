mod stream;
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    io::{self, BufRead, BufReader, Write},
    process::{Child, Command, Stdio},
    sync::{Arc, mpsc},
    thread,
};

type Result<T> = std::result::Result<T, &'static str>;
const UNAVAILABLE: &str = "Ollama unavailable. Start ollama serve and check the local model";

struct Request {
    report_mode: bool,
    stream: bool,
    url: String,
    body: Value,
    headers: Vec<String>,
    local: bool,
    markdown: bool,
    pointer: &'static str,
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
            | ("anthropic" | "openrouter" | "custom", "max_tokens")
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

fn chat_prompt(input: &Value, filetype: &str) -> String {
    let instruction = if filetype == "markdown" {
        "Continue the Markdown document at <cursor>. Match the surrounding language, style and formatting. Return only a short insertion, including any necessary leading space, without repeating context or adding commentary.".to_owned()
    } else {
        format!(
            "Return only the missing code at <cursor>. Filetype: {filetype}. Continue directly from the preceding characters. Preserve necessary whitespace. Do not repeat context or include Markdown fences or explanations."
        )
    };
    let chat = &input["chat"];
    let context = |before: &str, after: &str| {
        if chat["context_order"] == "suffix_first" {
            format!("<contextAfterCursor>\n{after}\n<contextBeforeCursor>\n{before}<cursor>")
        } else {
            format!("{before}<cursor>{after}")
        }
    };
    let mut prompt = format!("{instruction}\n");
    if chat["include_examples"] == true {
        let examples = if filetype == "markdown" {
            [
                ("See the doc", " for details.", "umentation"),
                ("A quick ", " guide", "start"),
            ]
        } else {
            [
                ("print(mes", ")", "sage"),
                ("total = price ", " quantity", "*"),
            ]
        };
        for (before, after, insertion) in examples {
            prompt.push_str(&format!(
                "Example:\n{}\nInsertion: {insertion}\n",
                context(before, after)
            ));
        }
        prompt.push_str("Complete this:\n");
    }
    prompt.push_str(&context(
        input["prefix"].as_str().unwrap_or_default(),
        input["suffix"].as_str().unwrap_or_default(),
    ));
    prompt
}

fn prepare(input: &Value, modes: &HashMap<String, bool>) -> Result<Request> {
    let provider = input["provider"].as_str().unwrap_or_default();
    let model = input["model"]
        .as_str()
        .filter(|s| !s.trim().is_empty())
        .ok_or("Specify a model")?;
    if provider == "ollama" && model.to_ascii_lowercase().contains("cloud") {
        return Err("Select a local Ollama model");
    }
    let fim = match input.get("mode").and_then(Value::as_str).unwrap_or("auto") {
        "auto" if provider == "ollama" => match modes.get(model) {
            Some(&supported) => supported,
            None => {
                return Ok(Request {
                    report_mode: false,
                    stream: false,
                    url: "http://127.0.0.1:11434/api/show".into(),
                    body: json!({"model":model}),
                    headers: vec![],
                    local: true,
                    markdown: false,
                    pointer: "/capabilities",
                });
            }
        },
        "chat" | "auto" => false,
        "fim" if provider == "ollama" => true,
        "fim" => return Err("FIM requires Ollama"),
        _ => return Err("Unknown completion mode"),
    };
    let stream = input["stream"].as_bool().unwrap_or(false);
    let filetype = input["filetype"].as_str().unwrap_or_default();
    let markdown = filetype == "markdown";
    let prompt = if fim {
        String::new()
    } else {
        chat_prompt(input, filetype)
    };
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
            body["think"] = json!(false);
            if fim {
                // Ollama templates such as Qwen's select FIM only for a nonempty suffix.
                let suffix = input["suffix"]
                    .as_str()
                    .filter(|s| !s.is_empty())
                    .unwrap_or("\n");
                let hint = input["fim_hint"].as_str().unwrap_or_default();
                let prefix = input["prefix"].as_str().unwrap_or_default();
                body = json!({
                    "model": model, "prompt": format!("{hint}{prefix}"),
                    "suffix": suffix, "think": false,
                    "options": {"temperature": 0, "num_predict": 64}
                });
                generation_options(provider, input, &mut body)?;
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
            let method = if stream {
                "streamGenerateContent?alt=sse"
            } else {
                "generateContent"
            };
            format!("https://generativelanguage.googleapis.com/v1beta/models/{model}:{method}")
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
    if !fim {
        generation_options(provider, input, &mut body)?;
    }
    if url.chars().any(char::is_control) || url.contains('@') {
        return Err("Invalid endpoint");
    }
    if provider != "gemini" && (local || stream) {
        body["stream"] = json!(stream);
    }
    Ok(Request {
        report_mode: local && input["report_mode"] == true,
        stream,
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
            "--no-buffer",
            "--fail",
            "--globoff",
            "--proto",
            "=http,https",
            "--max-time",
            if self.pointer == "/capabilities" {
                "2"
            } else {
                "20"
            },
            "--max-filesize",
            "1048576",
            "--write-out",
            "\x1e%{http_code}",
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
        let (data, status) = raw.rsplit_once('\x1e').ok_or("Invalid HTTP response")?;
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
    Progress(u64, String),
    Finished(u64, String, Result<stream::Stream>),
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
    let mut modes = HashMap::new();
    let mut active: Option<(u64, Child, Arc<Request>)> = None;
    let mut pending: Option<Value> = None;
    for event in rx {
        let input: Value = match event {
            Event::Exit => break,
            Event::Input(input) => input,
            Event::Progress(id, text) => {
                if active.as_ref().is_some_and(|a| a.0 == id) {
                    println!("{}", json!({"id":id,"text":text,"partial":true}));
                }
                continue;
            }
            Event::Finished(id, raw, stream) => {
                if active.as_ref().map(|a| a.0) != Some(id) {
                    continue;
                }
                let (_, mut child, r) = active.take().unwrap();
                let code = child.wait().ok().and_then(|s| s.code());
                let success = code == Some(0);
                if let Some(mut input) = pending.take() {
                    // Resolve the original request here so cancellation cannot revive stale input.
                    let metadata = raw
                        .strip_suffix("\x1e200")
                        .and_then(|data| serde_json::from_str::<Value>(data).ok());
                    if success
                        && let Some(caps) =
                            metadata.as_ref().and_then(|v| v["capabilities"].as_array())
                    {
                        modes.insert(
                            r.body["model"].as_str().unwrap().to_owned(),
                            caps.iter().any(|c| c == "insert"),
                        );
                    } else {
                        input["mode"] = json!("chat");
                    }
                    input
                } else {
                    let result = if code == Some(22) || (success && !raw.ends_with("\x1e200")) {
                        r.parse(&raw)
                    } else if success
                        || (code == Some(28)
                            && raw.ends_with("\x1e200")
                            && stream.as_ref().is_ok_and(|s| s.received))
                    {
                        stream.and_then(|s| {
                            if s.received {
                                s.finish(&r)
                            } else {
                                r.parse(&raw)
                            }
                        })
                    } else {
                        Err(if r.local {
                            UNAVAILABLE
                        } else {
                            "Provider connection failed or timed out"
                        })
                    };
                    let mut reply = match result {
                        Ok(text) => json!({"id":id,"text":text}),
                        Err(error) => json!({"id":id,"error":error}),
                    };
                    if r.report_mode {
                        reply["mode"] = json!(if r.pointer == "/response" {
                            "fim"
                        } else {
                            "chat"
                        });
                        if let Some(supported) = modes.get(r.body["model"].as_str().unwrap()) {
                            reply["fim_supported"] = json!(supported);
                        }
                    }
                    println!("{reply}");
                    continue;
                }
            }
        };
        if let Some(cancel) = input["cancel"].as_u64() {
            if active.as_ref().is_some_and(|a| a.0 == cancel)
                && let Some((_, child, _)) = active.take()
            {
                stop(child);
                pending = None;
            }
            continue;
        }
        let Some(id) = input["id"].as_u64() else {
            continue;
        };
        if let Some((_, child, _)) = active.take() {
            stop(child);
            pending = None;
        }
        match prepare(&input, &modes).and_then(|r| Ok((r.start()?, r))) {
            Ok((mut child, request)) => {
                let stdout = child.stdout.take().unwrap();
                let request = Arc::new(request);
                let reader_request = Arc::clone(&request);
                let completed = tx.clone();
                thread::spawn(move || {
                    // Curl appends a record separator and status without a newline.
                    // Only complete lines can produce previews, even on a mid-token timeout.
                    let mut raw = Vec::new();
                    let mut reader = BufReader::new(stdout);
                    let mut stream = stream::Stream::default();
                    let mut result = Ok(());
                    loop {
                        let offset = raw.len();
                        match reader.read_until(b'\n', &mut raw) {
                            Ok(0) => break,
                            Ok(_)
                                if reader_request.stream
                                    && raw.last() == Some(&b'\n')
                                    && result.is_ok() =>
                            {
                                result = std::str::from_utf8(&raw[offset..])
                                    .map_err(|_| "Invalid provider response")
                                    .and_then(|line| {
                                        stream.line(line, &reader_request, id, &completed)
                                    });
                            }
                            Ok(_) => {}
                            Err(_) => {
                                result = Err("Invalid provider response");
                                break;
                            }
                        }
                    }
                    drop(reader);
                    let raw = String::from_utf8_lossy(&raw).into_owned();
                    let _ = completed.send(Event::Finished(id, raw, result.map(|_| stream)));
                });
                if request.pointer == "/capabilities" {
                    pending = Some(input);
                }
                active = Some((id, child, request));
            }
            Err(error) => println!("{}", json!({"id":id,"error":error})),
        }
    }
    if let Some((_, child, _)) = active {
        stop(child)
    }
}
