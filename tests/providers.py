"""Run the engine with a curl shim that routes every request to loopback."""

import json
import os
import select
import shutil
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import opencode

requests = []
started = threading.Event()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        data = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        requests.append((self.path, self.headers, data))
        model = data.get("model")
        if model == "slow":
            started.set()
            time.sleep(0.5)
        status = {"redirect": 307, "missing": 404, "bad": 401}.get(model, 200)
        self.send_response(status)
        self.send_header("Location", "/leak")
        self.end_headers()
        if model in ("live", "timeout") or ":streamGenerateContent" in self.path:
            gemini = ":streamGenerateContent?alt=sse" in self.path
            assert gemini or data["stream"]
            try:
                for chunk in ("`", "``rust\n", "hello", " world", "\n``", "`"):
                    if self.path.endswith("/api/chat"):
                        packet = {"message": {"content": chunk}}
                    elif self.path.endswith("/api/generate"):
                        packet = {"response": chunk}
                    elif self.path.endswith("/messages"):
                        packet = {"delta": {"type": "text_delta", "text": chunk}}
                    elif self.path.endswith(("/v1/completions", "/beta/completions")):
                        packet = {"choices": [{"text": chunk}]}
                    elif gemini:
                        parts = [{"thought": True, "text": "hidden"}, {"text": chunk}]
                        packet = {"candidates": [{"content": {"parts": parts}}]}
                    else:
                        packet = {"choices": [{"delta": {"content": chunk}}]}
                    body = json.dumps(packet)
                    if "/api/" not in self.path or "/api/v1/" in self.path:
                        body = ": ping\n\ndata: " + body + "\n"
                    self.wfile.write((body + "\n").encode())
                    if chunk == "hello":
                        if model == "timeout":
                            self.wfile.write(b'data: {"choices":["\xe2')
                            time.sleep(0.6)
                        else:
                            time.sleep(0.1)
                    if chunk == " world":
                        time.sleep(0.1)
            except (BrokenPipeError, ConnectionResetError):
                pass
            return
        message = {"content": "hello"}
        if model == "fenced":
            message["content"] = "```rust\r\n    fn demo() {}\r\n```\r\n"
        part = {"text": "hello"}
        if self.path.endswith("/api/show"):
            assert data == {"model": model}
            result = {
                "capabilities": ["insert"] if model == "coder" else ["completion"]
            }
            if model == "legacy":
                result = {}
        elif self.path.endswith("/api/chat"):
            result = {"message": message}
        elif self.path.endswith("/api/generate"):
            result = {"response": "" if model == "empty" else "&str"}
        elif self.path.endswith(("/v1/completions", "/beta/completions")):
            result = {"choices": [{"text": "" if model == "empty" else "&str"}]}
        elif self.path.endswith("/messages"):
            result = {"content": [part]}
        elif self.path.endswith(":generateContent"):
            result = {"candidates": [{"content": {"parts": [part]}}]}
        else:
            result = {"choices": [{"message": message}]}
        try:
            self.wfile.write(
                b"invalid" if model == "invalid" else json.dumps(result).encode()
            )
        except BrokenPipeError:
            pass


def run(folder, base):
    shim = Path(folder) / "curl"
    shim.write_text(f"""#!/usr/bin/env python3
import os,sys,json
args=sys.argv[1:]
assert 'synthetic' not in str(args) and 'OPENAI_API_KEY' not in os.environ
# Read only the URL directive. Leave the rest of stdin for real curl.
line=bytes()
while not line.endswith(bytes([10])):
    byte=os.read(0,1)
    assert byte
    line+=byte
url=json.loads(line.removeprefix(b'url = '))
if b'timeout' in line:
    args[args.index('--max-time')+1]='0.3'
args.extend(['--url' ,'{base}/'+url.split('://')[1]])
os.execv('{shutil.which("curl")}', ['curl',*args])
""")
    shim.chmod(0o700)
    proc = subprocess.Popen(
        ["target/debug/autopilot-nvim"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        text=True,
        env={
            "OPENAI_API_KEY": "synthetic-foreign",
            "PATH": folder + ":" + os.environ["PATH"],
        },
    )
    seq = 0

    def send(provider, model="demo", key="synthetic", filetype="rust", **options):
        nonlocal seq
        seq += 1
        print(
            json.dumps(
                {
                    "id": seq,
                    "filetype": filetype,
                    "provider": provider,
                    "model": model,
                    "key": key,
                    "endpoint": base + "/chat?synthetic",
                    "prefix": 'synthetic "x"\n',
                    "suffix": "end",
                    **options,
                }
            ),
            file=proc.stdin,
            flush=True,
        )

    def read():
        assert select.select([proc.stdout], [], [], 4)[0], "engine response timed out"
        reply = json.loads(proc.stdout.readline())
        assert reply["id"] == seq and "synthetic" not in str(reply), reply
        return reply

    for provider, path in {
        "openai": "api.openai.com/v1/chat/completions",
        "groq": "api.groq.com/openai/v1/chat/completions",
        "mistral": "api.mistral.ai/v1/chat/completions",
        "deepseek": "api.deepseek.com/chat/completions",
        "openrouter": "openrouter.ai/api/v1/chat/completions",
        "opencode": "opencode.ai/inference/openai/v1/chat/completions",
        "opencode-go": "opencode.ai/inference/go/openai/v1/chat/completions",
        "custom": base.split("//")[1] + "/chat?synthetic",
        "ollama": "127.0.0.1:11434/api/chat",
        "anthropic": "api.anthropic.com/v1/messages",
        "gemini": "generativelanguage.googleapis.com/v1beta/models/demo:generateContent",
    }.items():
        send(provider, mode="chat", fim_hint="FIM-only")
        reply = read()
        assert reply.get("text") == "hello", (provider, reply)
        url, h, d = requests[-1]
        assert url == "/" + path
        auth = {
            k: h[k] for k in ("x-api-key", "x-goog-api-key", "Authorization") if k in h
        }
        if provider == "gemini":
            assert auth == {"x-goog-api-key": "synthetic"}
            prompt = d["contents"][0]["parts"][0]["text"]
        else:
            assert d["model"] == "demo"
            prompt = d["messages"][0]["content"]
            if provider == "ollama":
                assert not auth and d["stream"] is False
                assert d["think"] is False
            elif provider == "anthropic":
                assert (
                    auth == {"x-api-key": "synthetic"}
                    and h["anthropic-version"] == "2023-06-01"
                    and d["max_tokens"]
                )
            else:
                assert auth == {"Authorization": "Bearer synthetic"}
        assert "FIM-only" not in prompt
        assert prompt.endswith('synthetic "x"\n<cursor>end')
        assert "Example:" not in prompt
        chat = {"context_order": "suffix_first", "include_examples": True}
        send(provider, mode="chat", chat=chat)
        assert read()["text"] == "hello"
        d = requests[-1][2]
        prompt = (
            d["contents"][0]["parts"][0]["text"]
            if provider == "gemini"
            else d["messages"][0]["content"]
        )
        assert prompt.count("Example:") == 2 and "Insertion: sage" in prompt
        assert prompt.endswith(
            '<contextAfterCursor>\nend\n<contextBeforeCursor>\nsynthetic "x"\n<cursor>'
        )
        if provider != "ollama":
            send(provider, key="")
            assert "key" in read()["error"]
    send("ollama", mode="chat", filetype="markdown", chat={"include_examples": True})
    assert read()["text"] == "hello"
    prompt = requests[-1][2]["messages"][0]["content"]
    assert "doc<cursor> for details." in prompt and "print(mes" not in prompt
    assert prompt.endswith('synthetic "x"\n<cursor>end')
    send("ollama", mode="fim", chat=chat, prefix="fn hello(name: ", suffix=")")
    assert read()["text"] == "&str"
    url, headers, data = requests[-1]
    assert url == "/127.0.0.1:11434/api/generate"
    assert "Authorization" not in headers and "messages" not in data
    assert data["prompt"] == "fn hello(name: " and data["suffix"] == ")"
    assert data["options"] == {"temperature": 0, "num_predict": 64, "stop": [")"]}
    opts = {"num_predict": 128, "temperature": 0.3, "stop": ["END"], "top_k": 10}
    send("ollama", mode="fim", suffix=")", options=opts)
    assert read()["text"] == "&str"
    assert requests[-1][2]["options"] == {**opts, "stop": ["END", ")"]}
    send("ollama", mode="chat", options=opts)
    assert read()["text"] == "hello"
    assert requests[-1][2]["options"] == opts
    for provider, limit in {
        "openai": "max_completion_tokens",
        "groq": "max_completion_tokens",
        "mistral": "max_tokens",
        "deepseek": "max_tokens",
        "openrouter": "max_tokens",
        "opencode": "max_tokens",
        "opencode-go": "max_tokens",
        "anthropic": "max_tokens",
        "custom": "max_tokens",
        "gemini": "max_output_tokens",
    }.items():
        send(provider, options={limit: 42, "top_p": 0.9, "stop": ["END"]})
        assert read()["text"] == "hello"
        body = requests[-1][2]
        if provider == "gemini":
            assert body["generationConfig"] == {
                "maxOutputTokens": 42,
                "topP": 0.9,
                "stopSequences": ["END"],
            }
        else:
            assert body[limit] == 42 and body["top_p"] == 0.9
            assert body["stop_sequences" if provider == "anthropic" else "stop"] == [
                "END"
            ]
    send("openai", options={"model": "other"})
    assert "Unsupported" in read()["error"]
    hint = "// Language: Rust\n// Indentation: 4 spaces\n\n"
    send("ollama", mode="fim", fim_hint=hint, prefix="fn hello_", suffix="()")
    assert read()["text"] == "&str"
    assert requests[-1][2]["prompt"] == hint + "fn hello_"
    assert requests[-1][2]["suffix"] == "()"
    send("ollama", "empty", mode="fim", suffix="")
    assert read()["text"] == ""
    assert requests[-1][2]["suffix"] == "\n"
    assert "stop" not in requests[-1][2]["options"]
    send("openai", mode="fim")
    assert "Ollama" in read()["error"]
    send("ollama", "fenced", mode="chat")
    assert read()["text"] == "    fn demo() {}"
    send("ollama", "fenced", mode="chat", filetype="markdown")
    assert read()["text"] == "```rust\n    fn demo() {}\n```\n"
    send("ollama", "slow", mode="chat")
    assert started.wait(2)
    print(json.dumps({"cancel": seq}), file=proc.stdin, flush=True)
    time.sleep(0.6)
    for model, expected in {
        "redirect": "rejected request",
        "missing": "Missing Ollama model",
        "bad": "credentials",
        "invalid": "Invalid provider JSON",
        "demo:cloud": "local Ollama",
        "": "Specify a model",
    }.items():
        send("ollama", model, mode="chat")
        assert expected in read()["error"]
    before_free = len(requests)
    for provider in ("opencode", "opencode-go"):
        for model in ("big-pickle", "demo-free"):
            send(provider, model)
            assert "OpenCode client" in read()["error"]
    assert len(requests) == before_free
    send("groq", key="synthetic\ninvalid")
    assert "key" in read()["error"]
    send("openai", "slow")
    print(json.dumps({"cancel": seq - 1}), file=proc.stdin, flush=True)
    assert read()["text"] == "hello"
    assert len(requests) == 46
    requests.clear()
    for model, expected in (
        ("coder", "&str"),
        ("writer", "hello"),
        ("coder", "&str"),
        ("writer", "hello"),
        ("legacy", "hello"),
    ):
        send("ollama", model, fim_hint=hint, chat={"context_order": "suffix_first"})
        assert read()["text"] == expected
        if model == "coder":
            assert requests[-1][2]["prompt"].startswith(hint)
        else:
            prompt = requests[-1][2]["messages"][0]["content"]
            assert hint not in prompt and "Example:" not in prompt
            assert prompt.endswith("<cursor>")
    assert [path.split("/")[-1] for path, _, _ in requests] == [
        "show",
        "generate",
        "show",
        "chat",
        "generate",
        "chat",
        "show",
        "chat",
    ]
    send("openai")
    assert read()["text"] == "hello" and len(requests) == 9
    send("ollama", "demo:cloud", mode="auto")
    assert "local Ollama" in read()["error"] and len(requests) == 9
    send("ollama", "coder", mode="chat")
    assert read()["text"] == "hello"
    send("ollama", "coder", mode="auto", report_mode=True)
    reply = read()
    assert reply["text"] == "&str" and reply["mode"] == "fim" and reply["fim_supported"]
    for provider, mode in (
        ("ollama", "chat"),
        ("ollama", "fim"),
        ("openai", "chat"),
        ("groq", "chat"),
        ("openrouter", "chat"),
        ("mistral", "fim"),
        ("deepseek", "fim"),
        ("opencode", "chat"),
        ("opencode-go", "chat"),
        ("custom", "chat"),
        ("anthropic", "chat"),
        ("gemini", "chat"),
    ):
        send(provider, "live", mode=mode, stream=True)
        assert read() == {"id": seq, "partial": True, "text": "hello"}
        assert read() == {"id": seq, "partial": True, "text": "hello world"}
        assert read() == {"id": seq, "text": "hello world"}
    for provider, path, expected in (
        ("mistral", "/api.mistral.ai/v1/fim/completions", "hello"),
        ("deepseek", "/api.deepseek.com/beta/completions", "&str"),
    ):
        send(
            provider,
            mode="fim",
            fim_hint="// rust\n",
            prefix="fn f(",
            suffix=")",
            options={"max_tokens": 32},
        )
        assert read()["text"] == expected
        url, headers, body = requests[-1]
        assert url == path and headers["Authorization"] == "Bearer synthetic"
        assert body == {
            "model": "demo",
            "prompt": "// rust\nfn f(",
            "suffix": ")",
            "temperature": 0,
            "max_tokens": 32,
            "stop": [")"],
        }
    endpoint = base + "/v1/completions"
    send("custom", mode="fim", endpoint=endpoint, prefix="fn hello(name: ", suffix=")")
    assert read()["text"] == "&str"
    path, headers, body = requests[-1]
    assert path.endswith("/v1/completions")
    assert headers["Authorization"] == "Bearer synthetic"
    assert body == {
        "model": "demo",
        "prompt": "fn hello(name: ",
        "suffix": ")",
        "stop": [")"],
        "max_tokens": 64,
        "temperature": 0,
    }
    for suffix, expected in (
        ("];", ["END", "]"]),
        ("}", ["END", "}"]),
        (" }", ["END"]),
    ):
        send(
            "custom",
            mode="fim",
            endpoint=endpoint,
            suffix=suffix,
            options={"stop": ["END"]},
        )
        assert read()["text"] == "&str"
        assert requests[-1][2]["stop"] == expected
    options = {"temperature": 0.3, "max_tokens": 32, "top_p": 0.9, "stop": ["\n"]}
    send(
        "custom",
        "empty",
        mode="fim",
        endpoint=endpoint,
        prefix="fn ",
        suffix="",
        fim_hint=hint,
        options=options,
    )
    assert read()["text"] == ""
    assert requests[-1][2] == {
        "model": "empty",
        "prompt": hint + "fn ",
        "suffix": "",
        **options,
    }
    send(
        "custom",
        "live",
        mode="fim",
        endpoint=endpoint,
        stream=True,
        suffix="}",
        options={"stop": ["END", "}"]},
    )
    assert read() == {"id": seq, "partial": True, "text": "hello"}
    assert read() == {"id": seq, "partial": True, "text": "hello world"}
    assert read() == {"id": seq, "text": "hello world"}
    assert requests[-1][2]["stop"] == ["END", "}"]
    send("custom", mode="auto", suffix=")")
    assert read()["text"] == "hello" and "messages" in requests[-1][2]
    assert "stop" not in requests[-1][2]
    send("custom", mode="fim")
    assert "error" in read()
    send("custom", mode="fim", stream=True, model="live")
    assert "error" in read()
    count = len(requests)
    send("custom", mode="fim", endpoint="http://example.org/v1/completions")
    assert "endpoint" in read()["error"]
    send("custom", mode="fim", key="")
    assert "API key" in read()["error"]
    assert len(requests) == count
    send("custom", "timeout", stream=True, endpoint=base + "/timeout")
    assert read()["partial"]
    assert read() == {"id": seq, "text": "hello"}
    proc.stdin.close()
    assert proc.wait(timeout=3) == 0


with (
    tempfile.TemporaryDirectory() as folder,
    ThreadingHTTPServer(("127.0.0.1", 0), Handler) as http,
):
    threading.Thread(target=http.serve_forever, daemon=True).start()
    run(folder, f"http://127.0.0.1:{http.server_port}")
    http.shutdown()

opencode.run()
print("provider tests passed")
