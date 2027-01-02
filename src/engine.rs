use crate::{
    Result,
    providers::{Response, prepare},
    request::Request,
    stream::Stream,
    transport::{self, stop},
};
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    io::{self, BufRead},
    process::Child,
    sync::{Arc, mpsc},
    thread,
};

enum Event {
    Input(Value),
    Progress(u64, String),
    Finished(u64, String, Result<Stream>),
    Exit,
}

pub fn run() {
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
    let mut local = crate::opencode::Worker::default();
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
                    let result = transport::finish(&r, code, &raw, stream);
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
            local.cancel(Some(cancel));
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
        local.cancel(None);
        if input["provider"] == "opencode-local" {
            local.submit(id, input);
            continue;
        }
        match prepare(&input, &modes).and_then(|r| Ok((r.start()?, r))) {
            Ok((mut child, request)) => {
                let stdout = child.stdout.take().unwrap();
                let request = Arc::new(request);
                let reader_request = Arc::clone(&request);
                let completed = tx.clone();
                thread::spawn(move || {
                    let (raw, stream) = transport::read(stdout, &reader_request, |text| {
                        let _ = completed.send(Event::Progress(id, text));
                    });
                    let _ = completed.send(Event::Finished(id, raw, stream));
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
