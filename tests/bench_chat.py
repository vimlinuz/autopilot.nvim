"""Benchmark engine-generated chat prompts against local Ollama."""

import itertools
import json
import statistics
import subprocess
import sys
import threading
import urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer

cases = [
    ("rust", "fn hello_", "world", '() { println!("Hello, world!"); }'),
    ("rust", "fn hello(name: ", "&str", ') { println!("Hello, {name}"); }'),
    ("python", "def square(x):\n    return x * ", "x", "\n"),
    ("lua", "local function greet(name)\n  print('Hi ' .. ", "name", ")\nend"),
    ("javascript", "const double = n => n ", "*", " 2;"),
    ("python", "import math\nprint(math.sq", "rt", "(9))"),
    ("rust", "fn main() {\n    print", "ln!", '("hi");\n}'),
    ("markdown", "Run the command in your term", "inal", " to continue."),
]
variants = list(itertools.product(["prefix_first", "suffix_first"], [False, True]))
results = {v: [] for v in variants}
model = sys.argv[1] if len(sys.argv) > 1 else "qwen2.5-coder:7b"


class Capture(BaseHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"])).decode()
        self.send_response(200)
        self.end_headers()
        self.wfile.write(json.dumps({"message": {"content": body}}).encode())


with HTTPServer(("127.0.0.1", 0), Capture) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    with subprocess.Popen(
        ["target/debug/examples/mock", str(server.server_port)],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        text=True,
    ) as proc:
        try:
            for i, (ft, prefix, expected, suffix) in enumerate(cases):
                for order, examples in variants[i % 4 :] + variants[: i % 4]:
                    req = {
                        "id": i + 1,
                        "provider": "ollama",
                        "model": model,
                        "mode": "chat",
                        "filetype": ft,
                        "prefix": prefix,
                        "suffix": suffix,
                        "chat": {"context_order": order, "include_examples": examples},
                    }
                    print(json.dumps(req), file=proc.stdin, flush=True)
                    body = json.loads(json.loads(proc.stdout.readline())["text"])
                    body["options"] = {"temperature": 0, "num_predict": 64}
                    with urllib.request.urlopen(
                        "http://127.0.0.1:11434/api/chat",
                        json.dumps(body).encode(),
                        timeout=120,
                    ) as response:
                        data = json.load(response)
                    output = data["message"]["content"]
                    results[order, examples].append(
                        (
                            output == expected,
                            data["prompt_eval_count"],
                            data["prompt_eval_duration"] / 1e6,
                        )
                    )
                    print(
                        i,
                        order,
                        examples,
                        repr(output),
                        results[order, examples][-1],
                        flush=True,
                    )
        finally:
            proc.stdin.close()
print(model, "order, examples, exact matches, mean prompt tokens, median prompt ms")
for variant, rows in results.items():
    hits, tokens, ms = zip(*rows, strict=True)
    print(
        *variant,
        f"{sum(hits)}/{len(rows)}",
        statistics.mean(tokens),
        round(statistics.median(ms)),
    )
