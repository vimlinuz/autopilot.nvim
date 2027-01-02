# Choosing a completion mode

All three settings show inline suggestions. Set `mode` in `setup()` or in a filetype override.

| Mode                         | Providers                                                         | How it works                                                                                                                                                       |
| ---------------------------- | ----------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `"chat"`                     | All                                                               | Autopilot marks the cursor in the surrounding text and asks the model to return only the insertion. This works well for prose and models that follow instructions. |
| `"auto"` (default)           | All                                                               | Use FIM when local Ollama reports the `insert` capability. Otherwise use chat with the same provider and model.                                                    |
| `"fim"` (fill-in-the-middle) | Ollama and [compatible custom endpoints](providers.md#custom-fim) | The model receives the text on each side of the cursor separately. Try this for code if chat suggestions repeat what you already typed.                            |

In chat mode, Autopilot asks for a Markdown continuation in the surrounding style or includes the filetype in a code prompt. It strips a surrounding triple-backtick fence from code suggestions and preserves fences in Markdown.

### Automatic mode selection

```lua
require("autopilot").setup({
  provider = "ollama",
  model = "qwen2.5-coder:7b",
  mode = "auto",
  models_by_filetype = {
    markdown = "hence-mini",
  },
})
```

You can omit `mode = "auto"` for the same behavior. Both models use automatic selection. On the first request for each Ollama model, Autopilot sends only the model name to local `/api/show`. It checks for `insert` in the reported capabilities and caches the decision until the engine restarts. Restart Neovim after replacing a model under the same tag.

If the check fails or capabilities are missing, that request uses chat and the next request retries detection. Other providers always use chat in automatic mode. A failed FIM completion does not trigger a second completion request. You can still force `"chat"` or `"fim"` for a specific filetype.

### Chat prompts

If a chat model repeats the beginning of a line, try putting the text before the cursor last. Update both the plugin and Rust engine to use these settings.

```lua
require("autopilot").setup({
  model = "qwen2.5-coder:7b",
  mode = "chat", -- force chat even if Ollama supports FIM
  chat = {
    context_order = "suffix_first",
    include_examples = true,
  },
})
```

- `"prefix_first"` (default) keeps the source in order, for example `fn hello(name: <cursor>)`.
- `"suffix_first"` sends the text after the cursor first, then ends the prompt with the prefix and cursor marker. The same example becomes

  ```text
  <contextAfterCursor>
  )
  <contextBeforeCursor>
  fn hello(name: <cursor>
  ```

- `include_examples` (default `false`) adds two examples in the selected order. For instance, `print(mes<cursor>)` needs just `sage`. Markdown buffers use prose examples.

These options apply to every chat provider, including chat selected by `auto`. They leave FIM requests unchanged. Examples and labels add prompt tokens outside the [context window](context.md#context-window). Autopilot does not remove repeated prefixes.

#### Local chat benchmark

With Ollama running and `qwen2.5-coder:7b` installed, run `cargo build` followed by `python3 tests/bench_chat.py`. Pass a local model tag as the first argument to compare another model. The script uses synthetic text and forces chat at temperature zero with a 64-token output limit.

One CPU run tested eight short gaps across Rust, Python, Lua, JavaScript and Markdown once per configuration. An exact match requires the raw reply to equal the expected insertion, including whitespace. This strict score can miss valid alternatives and counts fenced replies as misses before Autopilot strips code fences.

| Context order | Examples | Exact matches | Mean prompt tokens | Median prompt evaluation |
| ------------- | -------- | ------------- | ------------------ | ------------------------ |
| Prefix first  | Off      | 0/8           | 78.0               | 750 ms                   |
| Prefix first  | On       | 0/8           | 108.6              | 1,481 ms                 |
| Suffix first  | Off      | 0/8           | 86.8               | 905 ms                   |
| Suffix first  | On       | 1/8           | 134.3              | 2,027 ms                 |

Only the Lua case matched exactly. All four variants repeated the function definition for the Rust `fn hello_` case. This small sample gives little reason to change the defaults. Timings cover prompt processing only and depend on hardware and cache reuse.

### Fill-in-the-middle completion with Ollama

Use `mode = "fim"` with an Ollama model whose template supports a suffix. For example, run `ollama show qwen2.5-coder:7b --template` and look for `.Suffix` and FIM tokens. Update both the Lua plugin and the engine binary before enabling FIM.

This example uses FIM for code and keeps Markdown on chat.

```lua
require("autopilot").setup({
  provider = "ollama",
  model = "qwen2.5-coder:7b",
  mode = "fim",
  models_by_filetype = {
    markdown = { provider = "ollama", model = "hence-mini", mode = "chat" },
  },
})
```

String overrides inherit the top-level mode, so use a table for Markdown as shown above. Table overrides and sensitive-file model pins default to `auto`. To enable FIM only for Rust, set the top-level mode to `"chat"` and add `rust = { provider = "ollama", model = "qwen2.5-coder:7b", mode = "fim" }` under `models_by_filetype`.

FIM sends the text before and after the cursor separately as `prompt` and `suffix` to local Ollama at `/api/generate`. It skips chat instructions. At the end of a buffer, Autopilot supplies a newline as the suffix to activate Qwen's FIM template. This newline is only part of the request.

With `qwen2.5-coder:7b`, typing `fn hello(name: |)` with the cursor at `|` can yield just `&str`. When the next character is `)`, `]` or `}`, Autopilot asks Ollama to stop at that character. This can shorten suggestions containing nested delimiters. FIM defaults to 64 output tokens per response.

#### FIM hints

In a nearly empty file, you can give the model extra context by enabling either or both hints. Both default to `false`.

```lua
require("autopilot").setup({
  model = "qwen2.5-coder:7b",
  fim = {
    language_hint = true,
    indentation_hint = true,
  },
})
```

With both enabled, a Rust buffer containing `fn hello_` and configured for four spaces sends this prefix to Ollama.

```rust
// Language: Rust
// Indentation: 4 spaces

fn hello_
```

Autopilot adds the comments only to FIM requests, including those selected by `auto`. They leave the buffer, suffix, chat requests and source context budget unchanged. The settings apply across filetypes. Autopilot uses the buffer's `filetype` and a known line comment marker or a line-style `commentstring`. It skips hints when either the filetype or marker is unavailable.

With `expandtab` enabled, the width comes from `shiftwidth` (or `tabstop` when `shiftwidth` is zero). Otherwise the hint requests tabs.

Hints are suggestions. In a small local comparison with `qwen2.5-coder:7b` at temperature zero, we tried each prefix once with both hints and once without. Rust (`fn hello_`) returned identical code, Python (`def hello_`) added explanatory comments with hints, and Lua (`local function hello_`) used four spaces even with a two-space hint.
