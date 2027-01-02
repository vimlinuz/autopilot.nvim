//! OpenCode v2 temporary prompt sessions. Only the owned server receives context.
use crate::{Result, prompt::chat_prompt, request::unfence, stream::Stream};
use reqwest::{Client, Method, Response};
use serde_json::{Value, json};
use std::{
    io::{BufRead, BufReader},
    path::PathBuf,
    process::{Child, Command, Stdio},
    sync::mpsc,
    thread,
    time::Duration,
};
use tokio::{runtime::Handle, sync::watch};

const START: &str = "Cannot start OpenCode. Install OpenCode v2 on PATH";
const FAILED: &str = "OpenCode session request failed";
const LOST: &str = "OpenCode event stream timed out or closed";

struct Job {
    id: u64,
    input: Value,
    cancelled: watch::Receiver<()>,
}

impl Job {
    fn current(&self) -> bool {
        self.cancelled.has_changed().is_ok()
    }
}

#[derive(Default)]
pub struct Worker {
    active: Option<(u64, watch::Sender<()>)>,
    sender: Option<mpsc::Sender<Job>>,
    handle: Option<thread::JoinHandle<()>>,
}

impl Worker {
    pub fn cancel(&mut self, id: Option<u64>) {
        if let Some((current, _)) = &self.active
            && id.is_none_or(|id| id == *current)
        {
            // Dropping the sender wakes the active event stream.
            self.active = None;
        }
    }

    pub fn submit(&mut self, id: u64, input: Value, runtime: &Handle, client: &Result<Client>) {
        let (cancel, cancelled) = watch::channel(());
        self.active = Some((id, cancel));
        let sender = self.sender.get_or_insert_with(|| {
            let runtime = runtime.clone();
            let client = client.clone();
            let (tx, rx) = mpsc::channel::<Job>();
            self.handle = Some(thread::spawn(move || {
                let mut server = None;
                for job in rx {
                    if !job.current() {
                        continue;
                    }
                    let result = runtime.block_on(complete(&mut server, &job, &client));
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
    client: Client,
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
    fn start(client: Client) -> Result<Self> {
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
            client,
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

    async fn request(&self, method: Method, path: &str, body: Option<Value>) -> Result<Response> {
        let mut request = self
            .client
            .request(method, format!("{}{path}", self.url))
            .basic_auth("opencode", Some(&self.password))
            .header("Content-Type", "application/json")
            .timeout(Duration::from_secs(if path == "/event" { 30 } else { 5 }));
        if let Some(body) = body {
            request = request.body(body.to_string());
        }
        let response = request.send().await.map_err(|_| FAILED)?;
        if !response.status().is_success()
            || response
                .content_length()
                .is_some_and(|n| n > crate::transport::MAX_BYTES as u64)
        {
            return Err(FAILED);
        }
        Ok(response)
    }

    async fn call(&self, method: Method, path: &str, body: Option<Value>) -> Result<Vec<u8>> {
        let mut response = self.request(method, path, body).await?;
        let mut data = Vec::new();
        while let Some(chunk) = response.chunk().await.map_err(|_| FAILED)? {
            if chunk.len() > crate::transport::MAX_BYTES - data.len() {
                return Err(FAILED);
            }
            data.extend_from_slice(&chunk);
        }
        Ok(data)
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

async fn complete(slot: &mut Option<Server>, job: &Job, client: &Result<Client>) -> Result<String> {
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
        *slot = Some(Server::start(client.clone()?)?);
    }
    let server = slot.as_ref().unwrap();
    if !job.current() {
        return Err(FAILED);
    }
    let body = json!({"title":"Autopilot completion","model":model_ref,
        "permissions":[{"action":"*","resource":"*","effect":"ask"}]});
    let response = server.call(Method::POST, "/session", Some(body)).await?;
    let session: Value = serde_json::from_slice(&response).map_err(|_| FAILED)?;
    let id = valid_id(&session["data"]["id"])?;
    let path = format!("/session/{id}");
    // Finish session creation before observing cancellation so we can delete it.
    let mut cancelled = job.cancelled.clone();
    let result = tokio::select! {
        biased;
        _ = cancelled.changed() => Err(FAILED),
        result = generate(server, job, id, &path) => result,
    };
    if result.is_err() {
        let _ = server
            .call(Method::POST, &format!("{path}/interrupt"), None)
            .await;
    }
    server.call(Method::DELETE, &path, None).await?;
    result
}

async fn generate(server: &Server, job: &Job, id: &str, path: &str) -> Result<String> {
    let mut events = server.request(Method::GET, "/event", None).await?;
    let mut remaining = crate::transport::MAX_BYTES;
    let mut line = Vec::new();
    let input = &job.input;
    let ft = input["filetype"].as_str().unwrap_or_default();
    let mut stream = Stream::default();
    let mut parts = Vec::new();
    let mut sent = false;
    while let Some(chunk) = events.chunk().await.map_err(|_| LOST)? {
        remaining = remaining.checked_sub(chunk.len()).ok_or(LOST)?;
        for fragment in chunk.split_inclusive(|b| *b == b'\n') {
            if !job.current() {
                return Err(FAILED);
            }
            line.extend_from_slice(fragment);
            if !line.ends_with(b"\n") {
                continue;
            }
            let event = line
                .strip_prefix(b"data:")
                .and_then(|data| serde_json::from_slice::<Value>(data).ok());
            line.clear();
            let Some(event) = event else {
                continue;
            };
            let data = &event["data"];
            let kind = event["type"].as_str().unwrap_or_default();
            // The stream is volatile. Wait for connection before submitting any context.
            if !sent && kind == "server.connected" {
                let prompt = format!("Do not use tools.\n{}", chat_prompt(input, ft));
                server
                    .call(
                        Method::POST,
                        &format!("{path}/prompt"),
                        Some(json!({"text":prompt})),
                    )
                    .await?;
                sent = true;
            }
            if data["sessionID"] != id {
                continue;
            }
            match kind {
                "permission.asked" => {
                    let request = valid_id(&data["id"])?;
                    server
                        .call(
                            Method::POST,
                            &format!("{path}/permission/{request}/reply"),
                            Some(json!({"decision":"reject"})),
                        )
                        .await?;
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
    }
    Err(LOST)
}
