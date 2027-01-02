mod engine;
mod opencode;
mod prompt;
mod providers;
mod request;
mod stream;
mod transport;

type Result<T> = std::result::Result<T, &'static str>;

fn main() {
    engine::run();
}
