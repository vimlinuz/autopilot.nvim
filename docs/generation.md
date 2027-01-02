# Generation options

[Back to settings](configuration.md#configuration) · [Parameters](#parameters) · [Provider support](#provider-support) · [Sensitive files](#sensitive-files)

Use `options` to control how much text the model writes and how much its suggestions vary. The [context window](context.md#context-window) controls how much text it reads.

## Quick start

```lua
require("autopilot").setup({
  provider = "ollama",
  model = "qwen2.5-coder:7b",
  options = { temperature = 0, num_predict = 64, top_p = 0.9 },

  models_by_filetype = {
    rust = {
      provider = "ollama",
      model = "qwen2.5-coder:7b",
      options = { num_predict = 128 },
    },
    markdown = {
      provider = "ollama",
      model = "hence-mini",
      options = { temperature = 0.3, num_predict = 256 },
    },
    python = {
      provider = "openai",
      model = "gpt-4.1-mini",
      options = { temperature = 0.1, max_completion_tokens = 128 },
    },
  },
})
```

Rust inherits temperature 0 and gets a longer completion budget. Markdown inherits `top_p = 0.9` and allows more variation. Python switches providers, so it receives only its own options. Configure the [OpenAI key](providers.md#choose-a-provider) before using that entry.

A model name alone inherits all global options. A table using the same provider overrides individual keys. A filetype's `stop` list replaces the global list in full.

## Parameters

These values are starting points. Try changing one setting at a time.

### `temperature`

Lower temperatures favor predictable suggestions. Try 0 for Rust and a higher value when drafting a blog post. Even at 0, identical output isn't guaranteed.

| Value | Behavior           | Suitable for      |
| ----- | ------------------ | ----------------- |
| 0     | Highly predictable | Programming       |
| 0.2   | Slight variation   | Code and comments |
| 0.5   | More flexibility   | Documentation     |
| 0.8   | More creative      | Creative writing  |

Autopilot accepts 0 through 2, or 0 through 1 for Anthropic.

### `num_predict`

Sets the maximum number of tokens Ollama generates per request. A token can be part of a word. The model can finish early. Longer generations can consume more resources and take longer to finish.

| Value | Suitable for                 |
| ----- | ---------------------------- |
| 32    | Short inline completions     |
| 64    | Everyday programming         |
| 128   | Longer functions             |
| 256   | Documentation and paragraphs |

Use a positive integer. Other providers use [different names](#provider-support) for this limit.

### `top_p`

Keeps the most likely tokens until their combined probability reaches the chosen threshold. Autopilot accepts 0 through 1.

- `0.5` gives a more conservative selection.
- `0.9` allows a broader selection.
- `1.0` removes this restriction.

### `top_k`

Limits the number of candidates at each generation step. Use a positive integer.

- `10` gives a narrow selection.
- `40` gives a moderate selection.
- `100` gives a broader selection.

With greedy decoding at temperature 0, `top_p` and `top_k` generally have little practical effect.

### `stop`

Supply a nonempty list of nonempty strings. Generation stops when the model emits any listed sequence. Choose one of these examples.

```lua
options = { stop = { "\n" } }   -- Stop at the first newline
options = { stop = { "\n\n" } } -- Allow multiple lines until a blank line
```

A suggestion that starts with a newline may appear empty with the first setting.

**Automatic stops for FIM** apply to Ollama and [custom FIM](providers.md#custom-fim). When the character immediately after the cursor is `)`, `]` or `}`, Autopilot adds it to the request’s stop list unless it is already there. For example, with `stop = { "\n" }` and the cursor just before `)`, the server receives both `"\n"` and `")"`.

This helps avoid repeating a closing bracket. A server that honors `stop` can also end a nested expression early if it generates the same bracket inside the suggestion. Chat requests use only your configured stops.

## Provider support

All routes accept `temperature`, `top_p` and `stop` in Lua. Autopilot translates these names to the provider's request format. Individual models and custom endpoints may impose stricter limits or reject sampling options.

| Provider                          | Output limit            | `top_k` |
| --------------------------------- | ----------------------- | ------- |
| Ollama chat and FIM               | `num_predict`           | Yes     |
| OpenAI and Groq                   | `max_completion_tokens` | No      |
| Anthropic and OpenRouter          | `max_tokens`            | Yes     |
| Gemini                            | `max_output_tokens`     | Yes     |
| Custom OpenAI-compatible endpoint | `max_tokens`            | No      |

**Defaults** for Ollama FIM and [custom FIM](providers.md#custom-fim) are temperature 0 and 64 output tokens. Use `num_predict` for Ollama and `max_tokens` for custom endpoints. Anthropic uses 256 output tokens. Other settings follow the model or provider defaults. Options apply to both streaming and non-streaming requests.

Setup rejects unsupported keys and invalid values. Credentials, endpoints, model selection and file access rules cannot be changed through `options`.

## Sensitive files

Sensitive files remain blocked by default. To opt in for one file, give its local Ollama entry its own options inside `setup`.

```lua
allow_sensitive_files = {
  {
    path = "config/credentials.json",
    ollama_model = "qwen2.5-coder:3b",
    options = { temperature = 0, num_predict = 32 },
  },
},
```

For [all sensitive files](privacy.md#use-ollama-for-all-sensitive-files), put `options` beside `ollama_model`. Filename overrides share those settings. Both forms inherit global options only when the default provider is Ollama. They take precedence over filetype settings. A shorter output limit does not reduce the sensitive context sent to the local model.
