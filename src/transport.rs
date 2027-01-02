use crate::{Result, providers::Response, request::Request, stream::Stream};
use std::{
    io::{BufRead, BufReader, Read, Write},
    process::{Child, Command, Stdio},
};

const UNAVAILABLE: &str = "Ollama unavailable. Start ollama serve and check the local model";

// Curl config syntax requires quoting backslashes and double quotes.
pub(crate) fn quote(value: &str) -> String {
    format!("\"{}\"", value.replace('\\', "\\\\").replace('"', "\\\""))
}

impl Request {
    pub fn start(&self) -> Result<Child> {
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
pub fn stop(mut child: Child) {
    let _ = child.kill();
    let _ = child.wait();
}

pub fn read(
    stdout: impl Read,
    request: &Request,
    progress: impl Fn(String),
) -> (String, Result<Stream>) {
    // Curl appends a record separator and status without a newline.
    // Only complete lines can produce previews, even on a mid-token timeout.
    let mut raw = Vec::new();
    let mut reader = BufReader::new(stdout);
    let mut stream = Stream::default();
    let mut result = Ok(());
    loop {
        let offset = raw.len();
        match reader.read_until(b'\n', &mut raw) {
            Ok(0) => break,
            Ok(_) if request.stream && raw.last() == Some(&b'\n') && result.is_ok() => {
                result = std::str::from_utf8(&raw[offset..])
                    .map_err(|_| "Invalid provider response")
                    .and_then(|line| stream.line(line, request, &progress));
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

    (raw, result.map(|_| stream))
}

pub fn finish(r: &Request, code: Option<i32>, raw: &str, stream: Result<Stream>) -> Result<String> {
    let success = code == Some(0);
    if code == Some(22) || (success && !raw.ends_with("\x1e200")) {
        r.parse(raw)
    } else if success
        || (code == Some(28)
            && raw.ends_with("\x1e200")
            && stream.as_ref().is_ok_and(|s| s.received))
    {
        stream.and_then(|s| {
            if s.received {
                s.finish(r)
            } else {
                r.parse(raw)
            }
        })
    } else {
        Err(if r.response.local() {
            UNAVAILABLE
        } else {
            "Provider connection failed or timed out"
        })
    }
}
