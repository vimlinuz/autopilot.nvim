mod engine;
mod opencode;
mod prompt;
mod providers;
mod request;
mod stream;
mod transport;

type Result<T> = std::result::Result<T, &'static str>;

fn main() {
    if std::env::args().nth(1).as_deref() == Some("--handshake") {
        println!("autopilot 1");
    }
    engine::run(|_| {});
}
