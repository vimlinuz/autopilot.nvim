import json
import os
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

seen = []
models = []


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        assert self.headers["Authorization"] == "Bearer synthetic"
        data = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        prompt = data["messages"][0]["content"]
        seen.append(prompt)
        models.append(data["model"])
        assert data["stream"]
        text = "```rust\nfirst second\nthird\n```"
        if "slow" in prompt:
            time.sleep(0.4)
            text = "stale"
        self.send_response(200)
        self.end_headers()
        try:
            if "cycle" in prompt:
                choice = "one" if seen.count(prompt) == 1 else "two"
                event = json.dumps({"choices": [{"delta": {"content": choice}}]})
                self.wfile.write(f"data: {event}\n\ndata: [DONE]\n\n".encode())
                return
            for chunk in (text[:12], text[12:], "stale"):
                event = json.dumps({"choices": [{"delta": {"content": chunk}}]})
                self.wfile.write(f"data: {event}\n\n".encode())
                time.sleep(0.2 if chunk == text[:12] else 1)
        except BrokenPipeError:
            pass


with (
    tempfile.TemporaryDirectory() as home,
    ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server,
):
    threading.Thread(target=server.serve_forever, daemon=True).start()
    subprocess.run(
        [
            "nvim",
            "--clean",
            "--headless",
            "-i",
            "NONE",
            "-c",
            "luafile tests/editor.lua",
        ],
        env={
            "HOME": home,
            "PATH": os.environ["PATH"],
            "MOCK": f"http://127.0.0.1:{server.server_port}/chat",
        },
        check=True,
        timeout=15,
    )
    assert (
        len(seen) == 5
        and seen[2] == seen[3] == seen[4]
        and "cycle" in seen[2]
        and models == ["writer", "runtime-rust", "demo", "demo", "demo"]
        and seen[0].startswith("Continue the Markdown document")
        and seen[1].startswith("Return only the missing code")
        and "Filetype: rust" in seen[1]
        and seen[0].endswith("slow<cursor>")
        and seen[1].endswith("pub fn <cursor>")
    ), seen
    server.shutdown()
print("editor tests passed")
