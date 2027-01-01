# autopilot.nvim

Inline AI code completion for Neovim. A Lua frontend previews edits and a persistent Rust process runs one cancellable HTTP request at a time. Nothing starts until you call `setup` and enter Insert mode.

## Install

Use Neovim 0.10+ with inline virtual text support. Clone this repository into your plugin directory or add the checkout to your runtime path. From the checkout, build the engine with Nix:

```sh
nix build
export PATH="$PWD/result/bin:$PATH"
```

Launch Neovim from that shell, install the binary with `nix profile install .`, or set `binary` to the absolute path of `result/bin/autopilot-nvim`. The Nix package includes curl on its search path. Alternatively, use Rust 1.88+ and `cargo install --locked --path .` with curl 8.4+ and Cargo's bin directory on PATH. The Lua module and engine must both be installed.

## Try a local model

[Install Ollama](https://ollama.com/download), start `ollama serve` if needed, and check `ollama list`. Use an installed local model tag. To download the example weights yourself, run `ollama pull qwen2.5-coder:1.5b`.

```lua
-- Omit this line if a plugin manager already loads the checkout.
vim.opt.runtimepath:prepend("/absolute/path/to/autopilot.nvim")
require("autopilot").setup({
  provider = "ollama",
  model = "qwen2.5-coder:1.5b",
})
```

In an empty Lua buffer, type `local function double(x)`, press Enter and pause. Review the gray suggestion. Use Alt-w for the next whitespace-delimited word, Alt-l through the next newline, Alt-a for everything remaining or Alt-e to dismiss. Escape clears the preview. Actual output depends on the model.

Ollama uses [native chat](https://docs.ollama.com/api/chat) at `http://127.0.0.1:11434/api/chat` without credentials, proxies or cloud fallback. Tags containing `cloud` are rejected. Use a trusted local daemon with locally stored weights. The plugin cannot control upstream routing by a server. If unavailable, check the service and port. A 404 usually means the exact model tag needs to be pulled.

Autopilot sends `"think": false` with every Ollama request to keep inline completions fast. No extra Neovim configuration is needed. If a model produces only thinking output and leaves `message.content` empty, Autopilot reports `Missing or oversized completion`. To check how your model responds with thinking disabled, run `ollama run hence-mini --think=false` using your installed model tag.

## Choose a provider

Call setup with one provider and an explicit model supported by your account. For example, with `OPENAI_API_KEY` already in Neovim's environment:

```lua
require("autopilot").setup({
  provider = "openai",
  model = "gpt-4.1-mini",
  binary = "autopilot-nvim",
  debounce_ms = 350,
  exclude = { "gitcommit", "gitrebase", "dotenv" },
  mappings = {
    accept = "<M-a>",
    word = "<M-w>",
    line = "<M-l>",
    dismiss = "<M-e>",
  },
})
```

Set any mapping to `false` to disable it. Existing mappings visible during setup take precedence. Run `:lua require("autopilot").stop()` to disable the plugin or call setup again to switch providers.

| Provider and protocol                                                                    | Key environment variable | Model selection                   |
| ---------------------------------------------------------------------------------------- | ------------------------ | --------------------------------- |
| [openai](https://platform.openai.com/docs/api-reference/chat/create)                     | OPENAI_API_KEY           | Chat Completions model ID         |
| [groq](https://console.groq.com/docs/api-reference)                                      | GROQ_API_KEY             | Groq chat model ID                |
| [openrouter](https://openrouter.ai/docs/api/api-reference/chat/create-a-chat-completion) | OPENROUTER_API_KEY       | vendor/model                      |
| [anthropic](https://platform.claude.com/docs/en/api/messages/create)                     | ANTHROPIC_API_KEY        | Claude Messages model ID          |
| [gemini](https://ai.google.dev/api/generate-content)                                     | GEMINI_API_KEY           | Bare generateContent model ID     |
| custom                                                                                   | AUTOPILOT_API_KEY        | OpenAI-compatible server model ID |

Only `custom` accepts a full endpoint. Use HTTPS or HTTP on 127.0.0.1 with an explicit port. A synchronous callback can replace the selected provider's environment lookup. Return only that provider's key.

```lua
require("autopilot").setup({
  provider = "custom",
  endpoint = "http://127.0.0.1:8080/v1/chat/completions",
  model = "local-model",
  api_key = function(provider)
    if provider == "custom" then return vim.env.MY_SERVER_KEY end
  end,
})
```

## Privacy and limits

- Entering Insert mode, moving or typing can send unsaved text around the cursor to the selected provider. This may include secrets and incur charges. Review the provider's retention policy. Set `vim.b.autopilot_disable = true` before entering sensitive buffers. Filetype exclusions depend on correct detection. Special, read-only and unmodifiable buffers are skipped.
- Context spans up to 40 preceding lines, the current line and 20 following lines. Windows over 32 KiB are skipped. Paths and other buffers are omitted. Keys, URLs and prompts travel via stdin. Avoid credentials in URLs. The engine ignores curl configuration files, does not follow redirects and reports generic errors without response bodies.
- Requests time out after 20 seconds. Cancellation stops local work and stale replies are discarded. A server may continue processing a request already received.
- Non-streaming text only, with one suggestion up to 16 KiB. Chat models can repeat context or return Markdown. Review suggestions before accepting. Multiline previews use virtual lines and may differ from the final layout mid-line.

## Development and offline demo

The flake pins nixpkgs and treefmt-nix. After fetching dependencies, the integration tests need no provider accounts, weights or external AI calls. They use synthetic text, temporary homes for headless Neovim and loopback HTTP. Run from the checkout:

```sh
nix build
nix develop -c cargo build --locked
nix develop -c cargo clippy --all-targets --all-features -- -D warnings
nix develop -c luacheck lua tests
nix develop -c ruff check tests
nix develop -c statix check
nix develop -c deadnix --fail .
nix develop -c python tests/providers.py
nix develop -c python tests/editor.py
nix fmt
nix flake check
```

The editor test demonstrates debouncing, exclusions, cancellation, multiline preview and staged acceptance against the Nix binary. The adapter tests route the Cargo binary's curl calls to a mock server. To restore project-local Codex skills from the tracked lock, run `nix develop -c skills install --frozen-lockfile`. Downloaded skill directories stay ignored.
