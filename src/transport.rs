use crate::{Result, providers::Response, request::Request, stream::Stream};
use reqwest::{Client, redirect::Policy};

pub(crate) const MAX_BYTES: usize = 1 << 20;

pub fn client() -> Result<Client> {
    Client::builder()
        .redirect(Policy::none())
        .no_proxy()
        .pool_max_idle_per_host(1)
        .build()
        .map_err(|_| "Cannot initialize HTTP client")
}

pub async fn send(client: &Client, r: &Request, progress: impl Fn(String)) -> Result<String> {
    let failed = if r.response.local() {
        "Ollama unavailable. Start ollama serve and check the local model"
    } else {
        "Provider connection failed or timed out"
    };
    let mut post = client
        .post(&r.url)
        .timeout(r.timeout)
        .header("Content-Type", "application/json")
        .body(r.body.to_string());
    for (name, value) in &r.headers {
        post = post.header(*name, value);
    }
    let mut response = post.send().await.map_err(|_| failed)?;
    match response.status().as_u16() {
        200 => {}
        401 | 403 => return Err("Provider rejected credentials"),
        404 if r.response.local() => {
            return Err("Missing Ollama model. Run ollama pull for the configured model");
        }
        404 => return Err("Model or endpoint not found"),
        429 => return Err("Provider rate limit reached"),
        _ => return Err("Provider rejected request. Check model and endpoint"),
    }
    if response
        .content_length()
        .is_some_and(|n| n > MAX_BYTES as u64)
    {
        return Err("Oversized provider response");
    }
    let mut raw = Vec::new();
    let mut start = 0;
    let mut stream = Stream::default();
    loop {
        let chunk = match response.chunk().await {
            Ok(Some(chunk)) => chunk,
            Ok(None) => break,
            // Keep only fully decoded events if a stream stalls mid-token.
            Err(e) if e.is_timeout() && stream.received => break,
            Err(_) => return Err(failed),
        };
        if chunk.len() > MAX_BYTES - raw.len() {
            return Err("Oversized provider response");
        }
        let offset = raw.len();
        raw.extend_from_slice(&chunk);
        if r.stream {
            for (i, byte) in chunk.iter().enumerate() {
                if *byte == b'\n' {
                    let end = offset + i + 1;
                    let line = std::str::from_utf8(&raw[start..end])
                        .map_err(|_| "Invalid provider response")?;
                    stream.line(line, r, &progress)?;
                    start = end;
                }
            }
        }
    }
    if stream.received {
        return stream.finish(r);
    }
    let data = String::from_utf8(raw).map_err(|_| "Invalid provider response")?;
    if r.response == Response::Capabilities {
        Ok(data)
    } else {
        r.parse(&data)
    }
}
