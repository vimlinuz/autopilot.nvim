use super::*;
use crate::transport;

#[test]
fn capability_probe_does_not_send_context_or_stream() {
    let input = json!({
        "provider":"ollama","model":"demo","stream":true,"report_mode":true,
        "prefix":"private","filetype":"markdown","key":"unused"
    });
    let request = prepare(&input, &HashMap::new()).unwrap();
    assert_eq!(request.response, Response::Capabilities);
    assert_eq!(request.body, json!({"model":"demo"}));
    assert!(request.headers.is_empty());
    assert!(!request.stream && !request.report_mode);
    for (supported, expected) in [(true, Response::Fim), (false, Response::OllamaChat)] {
        let modes = HashMap::from([("demo".to_owned(), supported)]);
        let request = prepare(&input, &modes).unwrap();
        assert_eq!(request.response, expected);
        assert!(request.stream && request.report_mode && request.markdown);
    }
}

#[test]
fn deltas_only_include_visible_text() {
    let mut text = String::new();
    Response::Anthropic.append(
        &json!({"delta":{"type":"input_json_delta","text":"skip"}}),
        &mut text,
    );
    Response::Anthropic.append(
        &json!({"delta":{"type":"text_delta","text":"first"}}),
        &mut text,
    );
    assert_eq!(text, "first");
    text.clear();
    Response::Gemini.append(
        &json!({"candidates":[{"content":{"parts":[
            {"text":"one"},{"thought":true,"text":"skip"},{"text":" two"}
        ]}}]}),
        &mut text,
    );
    assert_eq!(text, "one two");
}

#[test]
fn timeout_preserves_only_complete_stream_events() {
    let input = json!({"provider":"openai","model":"demo","key":"test","stream":true});
    let request = prepare(&input, &HashMap::new()).unwrap();
    let data =
        b"data: {\"choices\":[{\"delta\":{\"content\":\"ok\"}}]}\n\ndata: {\"choices\":\x1e200";
    let (raw, stream) = transport::read(&data[..], &request, |text| assert_eq!(text, "ok"));
    assert_eq!(
        transport::finish(&request, Some(28), &raw, stream).unwrap(),
        "ok"
    );
}
