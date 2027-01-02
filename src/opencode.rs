//! OpenCode v2 temporary prompt sessions. Only the owned server receives context.
use crate::{Result, prompt::chat_prompt, request::unfence, stream::Stream};
use serde_json::{Value, json};
use std::{
    io::{BufRead, BufReader, Write},
    path::PathBuf,
    process::{Child, Command, Stdio},
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
        mpsc,
    },
    thread,
    time::Duration,
};

const START: &str = "Cannot start OpenCode. Install OpenCode v2 on PATH";
const FAILED: &str = "OpenCode session request failed";
const LOST: &str = "OpenCode event stream timed out or closed";

struct Job {
    id: u64,
    input: Value,
    cancelled: Arc<AtomicBool>,
}

impl Job {
    fn current(&self) -> bool {
        !self.cancelled.load(Ordering::Relaxed)
    }
}

#[derive(Default)]
pub struct Worker {
    active: Option<(u64, Arc<AtomicBool>)>,
    sender: Option<mpsc::Sender<Job>>,
    handle: Option<thread::JoinHandle<()>>,
}

impl Worker {
    pub fn cancel(&mut self, id: Option<u64>) {
        if let Some((current, flag)) = &self.active
            && id.is_none_or(|id| id == *current)
        {
            flag.store(true, Ordering::Relaxed);
            self.active = None;
        }
    }

    pub fn submit(&mut self, id: u64, input: Value) {
        let cancelled = Arc::new(AtomicBool::new(false));
        self.active = Some((id, cancelled.clone()));
        let sender = self.sender.get_or_insert_with(|| {
            let (tx, rx) = mpsc::channel::<Job>();
            self.handle = Some(thread::spawn(move || {
                let mut server = None;
                for job in rx {
                    if !job.current() {
                        continue;
                    }
                    let result = complete(&mut server, &job);
                    if job.current() {
                        let id = job.id;
                        let reply = match result {
                            Ok(text) => json!({"id":id,"text":text,"mode":"chat"}),
                            Err(error) => json!({"id":id,"error":error}),
                        };
                        println!("{reply}");
                    }
                }
            }));
            tx
        });
        if sender
            .send(Job {
                id,
                input,
                cancelled,
            })
            .is_err()
        {
            println!("{}", json!({"id":id,"error":FAILED}));
        }
    }
}

impl Drop for Worker {
    fn drop(&mut self) {
        self.cancel(None);
        self.sender.take();
        if let Some(handle) = self.handle.take() {
            let _ = handle.join();
        }
    }
}

struct Server {
    child: Child,
    directory: PathBuf,
    url: String,
    password: String,
}

impl Drop for Server {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
        let _ = std::fs::remove_dir(&self.directory);
    }
}

fn random() -> Result<String> {
    let mut bytes = [0; 24];
    getrandom::fill(&mut bytes).map_err(|_| START)?;
    Ok(bytes.iter().map(|b| format!("{b:02x}")).collect())
}

impl Server {
    fn start() -> Result<Self> {
        let password = random()?;
        let directory = std::env::temp_dir().join(format!("autopilot-{}", random()?));
        std::fs::create_dir(&directory).map_err(|_| START)?;
        let child = Command::new("opencode")
            .args(["serve", "--stdio", "--hostname", "127.0.0.1", "--port", "0"])
            .current_dir(&directory)
            .env("OPENCODE_SERVER_PASSWORD", &password)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|_| {
                let _ = std::fs::remove_dir(&directory);
                START
            })?;
        let mut server = Self {
            child,
            directory,
            url: String::new(),
            password,
        };
        let stdout = server.child.stdout.take().unwrap();
        let (tx, rx) = mpsc::channel();
        thread::spawn(move || {
            let mut lines = BufReader::new(stdout).lines();
            if let Some(Ok(line)) = lines.next() {
                let _ = tx.send(line);
            }
            for _ in lines.map_while(std::result::Result::ok) {}
        });
        let line = rx
            .recv_timeout(Duration::from_secs(10))
            .map_err(|_| START)?;
        let info: Value = serde_json::from_str(&line).map_err(|_| START)?;
        let port = info["url"]
            .as_str()
            .and_then(|url| url.strip_prefix("http://127.0.0.1:"))
            .and_then(|port| port.parse::<u16>().ok())
            .filter(|port| *port != 0)
            .ok_or(START)?;
        server.url = format!("http://127.0.0.1:{port}/api");
        Ok(server)
    }

    fn curl(&self, method: &str, path: &str, body: Option<Value>) -> Result<Child> {
        let mut config = format!("user = \"opencode:{}\"\n", self.password);
        if let Some(body) = body {
            config.push_str(&format!("data-binary = {}\n", quote(&body.to_string())));
        }
        let mut child = Command::new("curl")
            .args([
                "-q",
                "-gfsN",
                "--noproxy",
                "*",
                "--max-time",
                if path == "/event" { "30" } else { "5" },
                "--max-filesize",
                "1048576",
                "-H",
                "Content-Type: application/json",
                "-X",
                method,
                "-K",
                "-",
            ])
            .arg(format!("{}{path}", self.url))
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|_| "Cannot start curl")?;
        if child
            .stdin
            .take()
            .unwrap()
            .write_all(config.as_bytes())
            .is_err()
        {
            stop(child);
            return Err(FAILED);
        }
        Ok(child)
    }

    fn call(&self, method: &str, path: &str, body: Option<Value>) -> Result<Vec<u8>> {
        let output = self
            .curl(method, path, body)?
            .wait_with_output()
            .map_err(|_| FAILED)?;
        if !output.status.success() {
            return Err(FAILED);
        }
        Ok(output.stdout)
    }
}

fn valid_id(value: &Value) -> Result<&str> {
    value
        .as_str()
        .filter(|s| {
            !s.is_empty()
                && s.bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
        })
        .ok_or(FAILED)
}

fn complete(slot: &mut Option<Server>, job: &Job) -> Result<String> {
    let input = &job.input;
    if !matches!(input["mode"].as_str(), None | Some("auto" | "chat")) {
        return Err("OpenCode local requires chat mode");
    }
    if !input["options"].is_null() {
        return Err("OpenCode local manages generation options");
    }
    let (provider, model) = input["model"]
        .as_str()
        .and_then(|m| m.split_once('/'))
        .filter(|(p, m)| {
            !p.is_empty()
                && !m.is_empty()
                && !m.starts_with('/')
                && !p.contains(char::is_whitespace)
                && !m.contains(char::is_whitespace)
        })
        .ok_or("Specify an OpenCode provider/model")?;
    let model_ref = match model.split_once('#') {
        Some((id, variant)) if !id.is_empty() && !variant.is_empty() && !variant.contains('#') => {
            json!({"providerID": provider, "id": id, "variant": variant})
        }
        Some(_) => return Err("Specify an OpenCode provider/model#variant"),
        None => json!({"providerID": provider, "id": model}),
    };
    if slot
        .as_mut()
        .is_none_or(|s| !matches!(s.child.try_wait(), Ok(None)))
    {
        *slot = Some(Server::start()?);
    }
    let server = slot.as_ref().unwrap();
    if !job.current() {
        return Err(FAILED);
    }
    let body = json!({"title":"Autopilot completion","model":model_ref,
        "permissions":[{"action":"*","resource":"*","effect":"ask"}]});
    let response = server.call("POST", "/session", Some(body))?;
    let session: Value = serde_json::from_slice(&response).map_err(|_| FAILED)?;
    let id = valid_id(&session["data"]["id"])?;
    let path = format!("/session/{id}");
    let result = generate(server, job, id, &path);
    if result.is_err() {
        let _ = server.call("POST", &format!("{path}/interrupt"), None);
    }
    server.call("DELETE", &path, None)?;
    result
}

fn generate(server: &Server, job: &Job, id: &str, path: &str) -> Result<String> {
    let mut events = server.curl("GET", "/event", None)?;
    let stdout = events.stdout.take().unwrap();
    let (tx, rx) = mpsc::channel();
    thread::spawn(move || {
        for line in BufReader::new(stdout)
            .lines()
            .map_while(std::result::Result::ok)
        {
            if let Some(data) = line.strip_prefix("data:")
                && let Ok(event) = serde_json::from_str::<Value>(data)
                && tx.send(event).is_err()
            {
                break;
            }
        }
    });
    let result = listen(server, job, id, path, rx);
    stop(events);
    result
}

fn listen(
    server: &Server,
    job: &Job,
    id: &str,
    path: &str,
    rx: mpsc::Receiver<Value>,
) -> Result<String> {
    let input = &job.input;
    let ft = input["filetype"].as_str().unwrap_or_default();
    let mut stream = Stream::default();
    let mut parts = Vec::new();
    let mut sent = false;
    while job.current() {
        let event = match rx.recv_timeout(Duration::from_millis(30)) {
            Ok(v) => v,
            Err(mpsc::RecvTimeoutError::Timeout) => continue,
            Err(_) => return Err(LOST),
        };
        let data = &event["data"];
        let kind = event["type"].as_str().unwrap_or_default();
        // The stream is volatile. Wait for connection before submitting any context.
        if !sent && kind == "server.connected" {
            let prompt = format!("Do not use tools.\n{}", chat_prompt(input, ft));
            server.call(
                "POST",
                &format!("{path}/prompt"),
                Some(json!({"text":prompt})),
            )?;
            sent = true;
        }
        if data["sessionID"] != id {
            continue;
        }
        match kind {
            "permission.asked" => {
                let request = valid_id(&data["id"])?;
                server.call(
                    "POST",
                    &format!("{path}/permission/{request}/reply"),
                    Some(json!({"decision":"reject"})),
                )?;
            }
            "session.text.delta" if input["stream"] == true => {
                stream.delta(
                    data["delta"].as_str().ok_or(FAILED)?,
                    ft == "markdown",
                    |text| {
                        if job.current() {
                            println!("{}", json!({"id":job.id,"text":text,"partial":true}));
                        }
                    },
                )?;
            }
            "session.text.ended" => parts.push(data["text"].as_str().ok_or(FAILED)?.to_owned()),
            "session.execution.succeeded" => {
                let text = parts.join("\n").replace("\r\n", "\n");
                let text = if ft == "markdown" {
                    &text
                } else {
                    unfence(&text)
                };
                if text.trim().is_empty() || text.len() > 16384 || text.contains('\0') {
                    return Err("Missing or oversized completion");
                }
                return Ok(text.to_owned());
            }
            "session.execution.failed" => {
                return Err(match data["error"]["type"].as_str() {
                    Some("provider.free-limit" | "provider.go-active") => {
                        "OpenCode free usage limit reached"
                    }
                    Some("provider.rate-limit") => "OpenCode rate limit reached",
                    Some("provider.auth") => "Check OpenCode authentication",
                    Some("provider.no-route") => "OpenCode model unavailable",
                    _ => FAILED,
                });
            }
            "session.execution.interrupted" => return Err(FAILED),
            _ => {}
        }
    }
    Err(FAILED)
}

// Curl config syntax requires quoting backslashes and double quotes.
pub(crate) fn quote(value: &str) -> String {
    format!("\"{}\"", value.replace('\\', "\\\\").replace('"', "\\\""))
}

fn stop(mut child: Child) {
    let _ = child.kill();
    let _ = child.wait();
}
