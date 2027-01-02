# Choose a model by filetype

Use `model` as the default and add an entry to `models_by_filetype` for each override. Run `:set filetype?` in a buffer to check its exact filetype. Install the model tags you use in Ollama first.

```lua
require("autopilot").setup({
  provider = "ollama",
  model = "qwen2.5-coder:7b",
  models_by_filetype = {
    markdown = "hence-mini",
    lua = "qwen2.5-coder:3b",
    nix = "qwen2.5-coder:3b",
  },
})
```

Python and other unlisted filetypes use the default 7B model. String overrides change only the model. They inherit the provider, mode, context settings, endpoint and key callback.

## Choose a provider by filetype

Use a string to change only the model. Use a table with both `provider` and `model` to select a different service.

```lua
require("autopilot").setup({
  provider = "ollama",
  model = "qwen2.5-coder:7b",
  models_by_filetype = {
    markdown = "hence-mini",
    python = { provider = "openai", model = "gpt-4.1-mini" },
    rust = {
      provider = "custom",
      model = "local-model",
      endpoint = "http://127.0.0.1:8080/v1/chat/completions",
      api_key = function() return vim.env.RUST_SERVER_KEY end,
    },
  },
})
```

**Python buffers in this example send surrounding text to OpenAI**, including unsaved edits. Markdown uses the default Ollama provider with `hence-mini`. Rust uses the specified OpenAI-compatible server. Unlisted filetypes use the default provider and model. A failed request never falls back to another provider.

String overrides inherit the default endpoint and key callback. Table overrides use the selected provider's [environment variable](providers.md#choose-a-provider) unless you supply an `api_key(provider)` callback in that table. They never inherit the top-level callback or endpoint. Each `custom` table requires its own `endpoint`. Ollama always skips key lookup.

## Choose a provider

Set a default provider and an explicit model supported by your account. For example, with `OPENAI_API_KEY` already in Neovim's environment:

```lua
require("autopilot").setup({
  provider = "openai",
  model = "gpt-4.1-mini",
})
```

With lazy.nvim, put `provider` and `model` in the existing `opts` table. Restart Neovim from a shell that has the key available. Run `:Autopilot status` in a sample file and verify the provider and model before entering Insert mode. If the route differs, check [filetype settings](#choose-a-provider-by-filetype) and [runtime overrides](runtime.md#choose-a-scope).

Ollama uses the local server and needs no API key. For API providers, make the matching environment variable available to Neovim.

| Provider and protocol                                                                    | Key environment variable | Model selection                   |
| ---------------------------------------------------------------------------------------- | ------------------------ | --------------------------------- |
| [openai](https://platform.openai.com/docs/api-reference/chat/create)                     | OPENAI_API_KEY           | Chat Completions model ID         |
| [groq](https://console.groq.com/docs/api-reference)                                      | GROQ_API_KEY             | Groq chat model ID                |
| [openrouter](https://openrouter.ai/docs/api/api-reference/chat/create-a-chat-completion) | OPENROUTER_API_KEY       | vendor/model                      |
| [anthropic](https://platform.claude.com/docs/en/api/messages/create)                     | ANTHROPIC_API_KEY        | Claude Messages model ID          |
| [gemini](https://ai.google.dev/api/generate-content)                                     | GEMINI_API_KEY           | Bare generateContent model ID     |
| custom                                                                                   | AUTOPILOT_API_KEY        | OpenAI-compatible server model ID |

### Custom endpoint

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

#### Custom FIM

Use `mode = "fim"` if your server and model support filling a gap using both `prompt` and `suffix`. Check that the server honors `suffix` even if it exposes `/v1/completions`. Some servers silently ignore it.

Update both the plugin and Rust binary. Set `AUTOPILOT_API_KEY` to the server's bearer token or use the callback above. For a local server that ignores authentication, use a placeholder such as `api_key = function() return "local" end` so you don't send another service's key.

```lua
require("autopilot").setup({
  provider = "custom",
  model = "qwen2.5-coder:7b", -- use the model ID served by your endpoint
  mode = "fim",
  endpoint = "http://127.0.0.1:8012/v1/completions",
  options = { max_tokens = 64, temperature = 0 }, -- defaults for custom FIM
})
```

For `fn hello(name: |)`, where `|` marks the cursor, Autopilot sends `"fn hello(name: "` as `prompt` and `")"` as `suffix`. It also sends `"stop": [")"]` automatically so the model can finish before the existing parenthesis. The server should return only the missing text, for example `{"choices":[{"text":"&str"}]}`. Streaming uses the same `choices[0].text` field in each server-sent event. Set `stream = false` for JSON-only servers.

Autopilot preserves an empty suffix at the end of the file. If the suffix starts with `)`, `]` or `}`, Autopilot adds that character to your [stop sequences](generation.md#stop) unless it is already listed. Custom endpoints receive the same buffer context as other providers, so use a server you trust.

With `custom`, `auto` always uses chat. Autopilot sends requests to the exact URL you configure. Switching modes leaves that URL unchanged. If your server uses separate paths, configure the matching endpoint and mode together in `setup()` or a [filetype override](providers.md#choose-a-provider-by-filetype).
