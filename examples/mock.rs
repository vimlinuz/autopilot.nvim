#[path = "../src/engine.rs"]
mod engine;
#[path = "../src/opencode.rs"]
mod opencode;
#[path = "../src/prompt.rs"]
mod prompt;
#[path = "../src/providers/mod.rs"]
mod providers;
#[path = "../src/request.rs"]
mod request;
#[path = "../src/stream.rs"]
mod stream;
#[path = "../src/transport.rs"]
mod transport;
type Result<T> = std::result::Result<T, &'static str>;

// Route all providers to loopback only in this test executable.
fn main() {
    let port: u16 = std::env::args().nth(1).unwrap().parse().unwrap();
    engine::run(|r| {
        if r.url.ends_with("/timeout") {
            r.timeout = std::time::Duration::from_millis(300);
        }
        let (_, path) = r.url.split_once("://").unwrap();
        r.url = format!("http://127.0.0.1:{port}/{path}");
    });
}
