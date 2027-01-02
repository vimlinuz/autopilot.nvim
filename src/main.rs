mod prompt;
mod providers;
mod request;
use providers::{Response, prepare};
use request::Request;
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

// Curl config syntax requires quoting backslashes and double quotes.
fn quote(value: &str) -> String {
    format!("\"{}\"", value.replace('\\', "\\\\").replace('"', "\\\""))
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
            if self.response == Response::Capabilities {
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
        if self.response.local() || self.url.starts_with("http://127.0.0.1:") {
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
                        Err(if r.response.local() {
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
                        reply["mode"] = json!(if r.response == Response::Fim {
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
                if request.response == Response::Capabilities {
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
