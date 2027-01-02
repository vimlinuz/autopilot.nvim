"""Run a mock OpenCode v2 server as the engine's opencode executable."""

import base64
import json
import os
import select
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


def serve():
    password = os.environ["OPENCODE_SERVER_PASSWORD"]
    auth = base64.b64encode(f"opencode:{password}".encode()).decode()
    calls = Path(sys.argv[0]).parent / "calls"
    assert not calls.exists()
    calls.write_text("start\n")
    prompt = threading.Event()
    rejected = threading.Event()
    session = {}

    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, *args):
            pass

        def record(self):
            assert self.headers["Authorization"] == "Basic " + auth
            with calls.open("a") as log:
                print(self.command, self.path, file=log)

        def do_POST(self):
            self.record()
            body = json.loads(
                self.rfile.read(int(self.headers.get("Content-Length", 0))) or "{}"
            )
            result = {}
            if self.path == "/api/session":
                prompt.clear()
                rejected.clear()
                assert body["permissions"] == [
                    {"action": "*", "resource": "*", "effect": "ask"}
                ]
                assert body["model"]["providerID"] == "opencode"
                session["model"] = body["model"]["id"]
                if session["model"] == "demo-free":
                    assert body["model"]["variant"] == "none"
                else:
                    assert "variant" not in body["model"]
                result = {"data": {"id": "ses_demo"}}
            elif self.path.endswith("/prompt"):
                assert 'synthetic "x"\n<cursor>end' in body["text"]
                session["connection"] = self.client_address
                prompt.set()
            elif self.path.endswith("/permission/req_1/reply"):
                assert body["decision"] == "reject"
                assert self.client_address == session["connection"]
                rejected.set()
            else:
                assert self.path.endswith("/interrupt")
            payload = json.dumps(result).encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

        def do_DELETE(self):
            self.record()
            self.send_response(204)
            self.end_headers()

        def do_GET(self):
            self.record()
            self.send_response(200)
            self.send_header("Connection", "close")
            self.end_headers()

            def emit(kind, **data):
                event = {"type": kind, "data": {"sessionID": "ses_demo", **data}}
                payload = f"data: {json.dumps(event)}\n\n".encode()
                self.wfile.write(payload[:10])
                self.wfile.write(payload[10:])

            emit("server.connected")
            assert prompt.wait(2)
            if session["model"] == "slow":
                time.sleep(5)
                return
            if session["model"] == "limit":
                emit("session.execution.failed", error={"type": "provider.free-limit"})
                return
            emit("session.text.ended", sessionID="other", text="wrong")
            emit("permission.asked", id="req_1")
            assert rejected.wait(2)
            emit("session.text.delta", delta="hello")
            emit("session.text.ended", text="hello")
            emit("session.execution.succeeded")

    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        print(json.dumps({"url": f"http://127.0.0.1:{server.server_port}"}), flush=True)
        server.serve_forever()


def run():
    with tempfile.TemporaryDirectory() as folder:
        cli = Path(folder) / "opencode"
        cli.write_text(f"#!{sys.executable}\n" + Path(__file__).read_text())
        cli.chmod(0o700)
        calls = Path(folder) / "calls"
        proc = subprocess.Popen(
            ["target/debug/autopilot-nvim"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            bufsize=0,
            env={"PATH": folder},
        )

        def send(**data):
            payload = {
                "provider": "opencode-local",
                "prefix": 'synthetic "x"\n',
                "suffix": "end",
                **data,
            }
            proc.stdin.write((json.dumps(payload) + "\n").encode())
            proc.stdin.flush()

        def read():
            assert select.select([proc.stdout], [], [], 5)[0]
            return json.loads(proc.stdout.readline())

        try:
            send(id=1, model="big-pickle")
            assert "provider/model" in read()["error"]
            send(id=2, model="opencode/big-pickle", stream=True)
            assert read() == {"id": 2, "text": "hello", "partial": True}
            assert read() == {"id": 2, "text": "hello", "mode": "chat"}
            send(id=3, model="opencode/slow")
            for _ in range(200):
                if calls.read_text().count("/prompt") == 2:
                    break
                time.sleep(0.01)
            assert calls.read_text().count("/prompt") == 2
            send(cancel=3)
            send(id=4, model="opencode/limit")
            reply = read()
            assert reply["id"] == 4 and "free usage limit" in reply["error"]
            send(id=5, model="opencode/demo-free#none")
            assert read() == {"id": 5, "text": "hello", "mode": "chat"}
            send(id=6, model="opencode/demo-free#")
            assert "#variant" in read()["error"]
            log = calls.read_text()
            assert log.count("DELETE /api/session/ses_demo") == 4
            assert log.count("/interrupt") == 2
        finally:
            proc.stdin.close()
            assert proc.wait(timeout=4) == 0


if __name__ == "__main__":
    if sys.argv[1:] and sys.argv[1] == "serve":
        serve()
    else:
        run()
