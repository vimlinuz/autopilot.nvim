use crate::{
    Result,
    providers::{Response, prepare},
    request::Request,
    transport,
};
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    io::{self, BufRead},
    sync::{Arc, mpsc},
    thread,
};

enum Event {
    Input(Value),
    Progress(u64, String),
    Finished(u64, Result<String>),
    Exit,
}

pub fn run(configure: impl Fn(&mut Request)) {
    let runtime = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(1)
        .enable_all()
        .build()
        .expect("Cannot start HTTP runtime");
    let client = transport::client();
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
    let mut active: Option<(u64, tokio::task::JoinHandle<()>, Arc<Request>)> = None;
    // Even when callers reuse an id, ignore queued events from aborted tasks.
    let mut generation = 0_u64;
    let mut pending: Option<Value> = None;
    for event in rx {
        let input: Value = match event {
            Event::Exit => break,
            Event::Input(input) => input,
            Event::Progress(token, text) => {
                if token == generation
                    && let Some((id, _, _)) = &active
                {
                    println!("{}", json!({"id":id,"text":text,"partial":true}));
                }
                continue;
            }
            Event::Finished(token, result) => {
                if token != generation {
                    continue;
                }
                let Some((id, _, r)) = active.take() else {
                    continue;
                };
                if let Some(mut input) = pending.take() {
                    let metadata = result
                        .ok()
                        .and_then(|data| serde_json::from_str::<Value>(&data).ok());
                    if let Some(caps) = metadata.as_ref().and_then(|v| v["capabilities"].as_array())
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
                && let Some((_, task, _)) = active.take()
            {
                task.abort();
                pending = None;
            }
            continue;
        }
        let Some(id) = input["id"].as_u64() else {
            continue;
        };
        if let Some((_, task, _)) = active.take() {
            task.abort();
            pending = None;
        }
        local.cancel(None);
        if input["provider"] == "opencode-local" {
            local.submit(id, input, runtime.handle(), &client);
            continue;
        }
        match prepare(&input, &modes).and_then(|r| Ok((client.clone()?, r))) {
            Ok((client, mut request)) => {
                configure(&mut request);
                generation += 1;
                let token = generation;
                let request = Arc::new(request);
                let reader_request = Arc::clone(&request);
                let completed = tx.clone();
                let task = runtime.spawn(async move {
                    let result = transport::send(&client, &reader_request, |text| {
                        let _ = completed.send(Event::Progress(token, text));
                    })
                    .await;
                    let _ = completed.send(Event::Finished(token, result));
                });
                if request.response == Response::Capabilities {
                    pending = Some(input);
                }
                active = Some((id, task, request));
            }
            Err(error) => println!("{}", json!({"id":id,"error":error})),
        }
    }
    if let Some((_, task, _)) = active {
        task.abort()
    }
}
