# autopilot.nvim

Inline AI completions for Neovim 0.10+. Use local Ollama models or an API provider, choose a different model for each filetype, and accept suggestions by word, line, or in full.

**[Documentation](https://vimlinuz.github.io/autopilot.nvim/) · [Install](#install) · [Quick start](#try-a-local-model) · [Keymaps](#keymaps) · [Settings](#configuration) · [Troubleshooting](#troubleshooting) · [Changelog](https://github.com/vimlinuz/autopilot.nvim/blob/main/CHANGELOG.md) · [MIT License](LICENSE)**

## Find a guide

| I want to…                                         | Go to                                                                                                                                                                                              |
| -------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Switch models or inspect the active route          | [Model picker](docs/runtime.md#open-the-picker) · [Switch providers](docs/runtime.md#switch-providers) · [All buffers](docs/runtime.md#compare-open-buffers) · [Runtime commands](docs/runtime.md) |
| Use Qwen for code and a writing model for Markdown | [Models by filetype](#choose-a-model-by-filetype)                                                                                                                                                  |
| Connect an API or mix local and cloud models       | [Providers and keys](#choose-a-provider) · [Providers by filetype](#choose-a-provider-by-filetype) · [Custom endpoint](#custom-endpoint)                                                           |
| Cycle through completions on demand                | [Multiple suggestions and demo](docs/multiple-suggestions.md)                                                                                                                                      |
| Build a custom spinner or statusline               | [Request and suggestion events](docs/events.md)                                                                                                                                                    |
| Tune randomness, output length and stop sequences  | [Generation options](docs/generation.md)                                                                                                                                                           |
| Control what the model sees                        | [Context window](#context-window) · [Privacy and limits](#privacy-and-limits)                                                                                                                      |
| Keep secrets local                                 | [Blocked files](#sensitive-files) · [Allow one file](#allow-one-sensitive-file-with-a-local-model) · [Use Ollama for all](#use-ollama-for-all-sensitive-files)                                     |
| Tune inline suggestions                            | [Auto, chat and FIM](#choosing-a-completion-mode) · [Spinner](#spinner) · [Keymaps](#keymaps)                                                                                                      |
| Understand how requests work                       | [Buffers and sessions](#multiple-buffers-and-neovim-sessions) · [Development and tests](#development-and-offline-demo)                                                                             |

## Install

You need Neovim 0.10+ and curl 8.4+ on your PATH. On Linux and macOS (x86-64 or ARM64) and Windows (x86-64), you can use a prebuilt engine without installing Rust. Linux builds target glibc.

### With lazy.nvim

Add this plugin spec and run `:Lazy sync`.

```lua
{
  "vimlinuz/autopilot.nvim",
  build = ":AutopilotInstall",
  opts = {
    provider = "ollama",
    model = "qwen2.5-coder:1.5b",
  },
}
```

Run `:checkhealth autopilot` to see the selected engine and curl version. Then [start a local model](#try-a-local-model) or [configure an API provider](#choose-a-provider). With lazy.nvim, edit `opts` instead of calling `setup()` a second time.

### With another plugin manager

Install `vimlinuz/autopilot.nvim` and call `require("autopilot").setup({ model = "qwen2.5-coder:1.5b" })`. The first setup downloads the engine in the background if needed. Wait for the installation message before requesting a completion.

### How engine selection works

1. A custom `binary` path or executable name takes priority. A missing custom binary is a configuration error.
2. If `autopilot-nvim` is on PATH, Autopilot uses that installation. You manage its version.
3. Otherwise Autopilot uses the engine matching the plugin's `Cargo.toml` version under `vim.fn.stdpath("data") .. "/autopilot/bin"`. It downloads the binary and its SHA-256 checksum from the matching [GitHub release](https://github.com/vimlinuz/autopilot.nvim/releases) over HTTPS and verifies the file before activating it.

Downloads require curl and a checksum tool (`sha256sum`, `shasum` or Windows PowerShell). A failed download leaves existing engines in place. Autopilot never compiles code automatically.

| Command                  | Effect                                                                             |
| ------------------------ | ---------------------------------------------------------------------------------- |
| `:AutopilotInstall`      | Install the matching engine if missing. Wait for verification before returning.    |
| `:AutopilotUpdate`       | Install the version required by the updated plugin. Update the plugin first.       |
| `:AutopilotUninstall`    | Remove managed versions only. Disable automatic installation to keep them removed. |
| `:checkhealth autopilot` | Check the engine path, platform and curl version.                                  |

### Offline or manual installation

Omit the lazy.nvim `build` hook and disable both automatic downloads. For example, to use a local executable, set these options in `opts` or `setup()`.

```lua
{
  auto_install = false,
  auto_update = false,
  binary = "/absolute/path/to/autopilot-nvim",
}
```

If you manage the engine on PATH, omit `binary`. For an unsupported platform or a failed download, choose one of the following methods.

**With Cargo** (Rust 1.88+)

```sh
cargo install --locked autopilot-nvim
```

To build from the plugin checkout, run `cargo install --locked --path .` there.

**With Nix** (from the checkout)

```sh
nix build
export PATH="$PWD/result/bin:$PATH"
```

Launch Neovim from that shell. For a persistent installation, use `nix profile install .`. The Nix package includes curl on its search path.

> **Privacy:** Entering Insert mode can send unsaved text to your selected provider. Autopilot [blocks common sensitive filenames](#sensitive-files) by default. It cannot detect secrets inside ordinary files.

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

In a Lua buffer, type `local function double(x)`, press Enter and pause. Review the inline suggestion and press **Alt-a** to accept it. [No suggestion?](#troubleshooting)

Prefer an API? Skip Ollama and [configure a provider](#choose-a-provider).

## Keymaps

| Insert mode | Mapping   | Action                                  |
| ----------- | --------- | --------------------------------------- |
| Alt-a       | `accept`  | Accept the remaining suggestion         |
| Alt-w       | `word`    | Accept through the next word            |
| Alt-l       | `line`    | Accept through the next newline         |
| Alt-e       | `dismiss` | Dismiss the suggestion                  |
| Alt-]       | `next`    | Next suggestion when cycling is enabled |
| Alt-[       | `prev`    | Previous cached suggestion              |
| Esc         | —         | Leave Insert mode and clear the preview |

To change a shortcut or disable one, add `mappings = { accept = "<C-y>", word = false }` inside your existing `setup()` table. Existing mappings visible during setup take precedence.

## Configuration

Call `setup()` once with the settings you need. Each full example below is an alternative configuration. Combine the relevant fields in one table.

| Option                     | Default                                                        | Purpose                                                                                         |
| -------------------------- | -------------------------------------------------------------- | ----------------------------------------------------------------------------------------------- |
| `provider`                 | `"ollama"`                                                     | [Choose a provider](#choose-a-provider)                                                         |
| `model`                    | Required for the default route                                 | Model tag or API model ID                                                                       |
| `model_picker`             | `{ model_scope = "buffer" }`                                   | [Choose the default scope for model selection and reset](docs/runtime.md#choose-a-scope)        |
| `models_by_filetype`       | `{}`                                                           | [Override the model](#choose-a-model-by-filetype) or [provider](#choose-a-provider-by-filetype) |
| `mode`                     | `"auto"`                                                       | [Choose between FIM and chat](#choosing-a-completion-mode)                                      |
| `chat`                     | `{ context_order = "prefix_first", include_examples = false }` | [Change chat context order and add examples](#chat-prompts)                                     |
| `fim`                      | `{ language_hint = false, indentation_hint = false }`          | [Add language and indentation hints to FIM requests](#fim-hints)                                |
| `stream`                   | `true`                                                         | [Show suggestions as they arrive](#streaming-completions)                                       |
| `options`                  | Provider and mode defaults                                     | [Generation parameters by provider and filetype](docs/generation.md)                            |
| `completion`               | Autopilot ghost text only                                      | [Blink.cmp, nvim-cmp and native LSP](#completion-interfaces)                                    |
| `n_completions`            | `1`                                                            | [Maximum cached suggestions at the cursor](#multiple-suggestions)                               |
| `context_window`           | `4096`                                                         | [Characters around the cursor](#context-window)                                                 |
| `context_ratio`            | `0.75`                                                         | Share reserved for text before the cursor                                                       |
| `debounce_ms`              | `350`                                                          | Wait after typing or moving before requesting a completion                                      |
| `throttle_ms`              | `1000`                                                         | [Minimum time between completion requests](#debounce-and-throttle)                              |
| `stream_animation`         | `{ enabled = true, duration = 80, fps = 30 }`                  | [Smooth text reveal](#streaming-completions)                                                    |
| `accept_animation`         | `{ enabled = true, duration = 160, fps = 60 }`                 | [Syntax color sweep](#acceptance-animation)                                                     |
| `spinner`                  | `true`                                                         | [Animate pending requests](#spinner)                                                            |
| `mappings`                 | [Default shortcuts](#keymaps)                                  | Customize Insert mode keys                                                                      |
| `exclude`                  | `gitcommit`, `gitrebase`, `dotenv`                             | Skip these filetypes                                                                            |
| `allow_sensitive_files`    | `false`                                                        | [Control sensitive file exceptions](#sensitive-files)                                           |
| `extra_sensitive_patterns` | `{}`                                                           | Additional filename or path globs to block                                                      |
| `endpoint`                 | Unset                                                          | [Custom provider URL](#custom-endpoint)                                                         |
| `api_key`                  | [Provider environment variable](#choose-a-provider)            | Optional key callback for API providers                                                         |
| `auto_install`             | `true`                                                         | Download the first managed engine during setup if no external engine is selected                |
| `auto_update`              | `true`                                                         | Download a matching version during setup when another managed version exists                    |
| `binary`                   | `"autopilot-nvim"`                                             | Engine executable name or absolute path                                                         |

To disable completion in the current buffer, run `:lua vim.b.autopilot_disable = true`. Set it to `false` to resume. To stop the plugin across buffers, run `:lua require("autopilot").stop()`. Call `setup()` again to restart it.

### Completion interfaces

Autopilot shows ghost text by default. These are the defaults for the `completion` field inside `setup()`.

```lua
completion = {
  inline = true,
  blink = false,
  cmp = false,
  lsp = false,
  lsp_inline = false,
},
```

Choose one menu source. Set `inline = false` for a menu alone. With Autopilot ghost text enabled, opening the menu hides the preview. The adapters share the active request and final suggestion at the same buffer, cursor and edit. Each uses the same file restrictions, provider, debounce and throttle. Menus and native inline completion wait for the final result. Streaming previews, cycling, partial acceptance and Autopilot's keymaps apply only to Autopilot ghost text.

#### Blink.cmp

If you use [Blink.cmp](https://github.com/Saghen/blink.cmp), set `completion = { blink = true }` in Autopilot. Add `"autopilot"` to your existing Blink sources and register the provider in Blink's configuration.

```lua
sources = {
  default = { "lsp", "path", "snippets", "buffer", "autopilot" },
  providers = {
    autopilot = {
      name = "Autopilot",
      module = "autopilot.completion.blink",
      async = true,
    },
  },
},
```

#### nvim-cmp

If you use [nvim-cmp](https://github.com/hrsh7th/nvim-cmp), set `completion = { cmp = true }` in Autopilot. Add the source to your existing nvim-cmp configuration.

```lua
sources = {
  { name = "nvim_lsp" },
  { name = "autopilot" },
  { name = "buffer" },
},
```

Autopilot registers the source during setup and retries on InsertEnter if nvim-cmp hasn't loaded yet. Neither completion plugin is installed automatically.

#### Native LSP completion

Set `completion = { inline = false, lsp = true }` on Neovim 0.11+ to enable the built-in popup. Autopilot runs a Lua LSP server inside Neovim. No additional executable is required. Enable completion for your other language servers too if you want their suggestions in the same menu. For manual completion, add this to your Neovim configuration.

```lua
vim.opt.completeopt = { "menu", "menuone", "noselect" }
vim.keymap.set("i", "<C-Space>", vim.lsp.completion.get)
```

Press **Ctrl-Space** to request suggestions, **Ctrl-N** to select one and **Ctrl-Y** to accept. Blink and nvim-cmp can also receive these items through their LSP sources. Leave `lsp` off when using a dedicated Autopilot menu source to avoid duplicate entries.

#### Native LSP inline completion

Set `completion = { lsp_inline = true }` on Neovim 0.12+ to let Neovim display ghost text. This takes precedence over `inline` and enables native inline completion in attached buffers, including other supporting clients. Neovim requests suggestions automatically. To accept with **Alt-A**, add this mapping.

```lua
vim.keymap.set("i", "<M-a>", function()
  vim.lsp.inline_completion.get()
end)
```

On older Neovim versions Autopilot warns and skips unsupported interfaces. The default ghost text continues to work on Neovim 0.10+.

### Multiple suggestions

Set `n_completions = 3` to try up to three suggestions. **Alt-]** requests the next alternative on demand. **Alt-[** revisits cached suggestions. The default of `1` keeps cycling and the indicator off.

![Qwen generates three Rust suggestions. The counter moves from 3/3 to 2/3 and back without another request, then disappears on acceptance.](docs/demos/multiple-suggestions.gif)

[Try the Qwen demo, customize the keys and learn how caching works](docs/multiple-suggestions.md)

### Streaming completions

![A Rust completion streams in as ghost text. Alt-a reveals syntax colors from left to right, followed by a slow replay.](docs/demos/smooth-streaming.gif)

The demo shows streaming and [acceptance](#acceptance-animation) at normal speed, then replays the color sweep five times slower. It uses Neovim preview and highlight updates from a simulated slow API response. Colors are illustrative.

Ghost text starts appearing as soon as usable text arrives. The engine sends partial previews at most once every 50 ms. Neovim reveals longer chunks over up to 80 ms at a target of 30 frames per second. Single characters and final results appear immediately. New chunks join the current animation without extending it.

Set `stream_animation = { enabled = false }` for instant previews or customize the duration in milliseconds and frame rate independently of the spinner.

```lua
require("autopilot").setup({
  model = "qwen2.5-coder:7b",
  stream_animation = { enabled = true, duration = 120, fps = 45 },
})
```

Accepting stops generation and uses the latest received text, including characters still being revealed. Word and line acceptance leave the rest available. Typing, moving or dismissing cancels the request. If the request times out, you can still accept usable text already received.

Streaming defaults to `true` for every provider, including custom endpoints. Set `stream = false` to wait for complete responses. Filetype overrides inherit this setting unless they specify their own value.

```lua
require("autopilot").setup({
  model = "qwen2.5-coder:7b",
  stream = false,
  models_by_filetype = {
    rust = { provider = "ollama", model = "qwen2.5-coder:7b", stream = true },
  },
})
```

Update both the Lua plugin and Rust binary for streaming. If a custom endpoint rejects streaming requests, disable streaming for that route. Autopilot never retries a completion automatically.

### Acceptance animation

Press **Alt-a** to insert the suggestion immediately. Your colorscheme’s syntax colors sweep across each accepted line from left to right. With **Alt-w** or **Alt-l**, only the accepted word or line animates. The remaining suggestion stays dim. You can keep typing or move the cursor to end the effect early.

The default sweep takes 160 ms and targets 60 frames per second. To slow it down, add this field to your existing `setup()` table.

```lua
accept_animation = { enabled = true, duration = 300, fps = 60 },
```

Both `duration` (milliseconds) and `fps` take positive integers. Set `accept_animation = { enabled = false }` for immediate syntax colors. This setting works independently of `stream`, `stream_animation` and `spinner`.

### Debounce and throttle

Autopilot uses these defaults even if you omit both settings.

```lua
require("autopilot").setup({
  model = "qwen2.5-coder:7b",
  debounce_ms = 350,
  throttle_ms = 1000,
})
```

By default, Autopilot waits for 350 ms of inactivity before requesting a completion and leaves at least 1000 ms between request starts. These waits overlap.

Autopilot keeps only the latest edit while waiting. Dismissing the suggestion or leaving Insert mode cancels the queued request. All buffers and providers in one Neovim instance share the interval. Separate Neovim instances schedule independently. Set `throttle_ms = 0` to use debounce alone.

### Spinner

Autopilot uses the `"dots"` theme by default (`spinner = true`). Set `spinner = "braille"` in `setup()` to change themes or `spinner = false` to hide both spinner phases independently of the streaming text reveal.

| Theme       | Waiting frames  | Generating frames     |
| ----------- | --------------- | --------------------- |
| `"dots"`    | `·` → `· ·`     | `●··` → `•●·` → `·•●` |
| `"braille"` | `⠁` → `⠂` → `⠄` | `⠋` → `⠙` → `⠹`       |
| `"pulse"`   | `·` → `∘`       | `○` → `◉` → `●`       |
| `"orbit"`   | `───` → `─·─`   | `●──` → `─●─` → `──●` |

**Waiting** appears only when [debounce](#debounce-and-throttle) has elapsed and throttling still delays the request. It updates every 300 ms. Setting `throttle_ms = 0` skips this phase.

**Generating** takes over immediately when a queued request starts. If no waiting indicator was visible, Autopilot waits 180 ms to avoid flashing on fast replies. Built-in themes update every 100 ms. The spinner disappears when the first preview arrives, the request finishes or you cancel it. Streaming previews have no trailing symbols.

#### Custom animation

[Try a six-character Japanese spinner](docs/events.md#six-character-japanese-spinner) that scrolls katakana across the end of the line.

Supply both phases with a nonempty list of single-line strings and a positive integer interval in milliseconds. Use frames of equal display width to keep the animation steady.

```lua
require("autopilot").setup({
  model = "qwen2.5-coder:7b",
  spinner = {
    waiting = { frames = { "·", "∘" }, interval = 300 },
    generating = { frames = { "○", "◉", "●", "◉" }, interval = 100 },
  },
})
```

#### Spinner colors

`AutopilotWaiting` links to `Comment` and `AutopilotSpinner` links to `Special` by default. To customize the colors, set the links after loading your colorscheme.

```lua
vim.api.nvim_set_hl(0, "AutopilotWaiting", { link = "NonText" })
vim.api.nvim_set_hl(0, "AutopilotSpinner", { link = "DiagnosticInfo" })
```

[Back to top](#autopilotnvim)

## Choose a model by filetype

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

String overrides inherit the default endpoint and key callback. Table overrides use the selected provider's [environment variable](#choose-a-provider) unless you supply an `api_key(provider)` callback in that table. They never inherit the top-level callback or endpoint. Each `custom` table requires its own `endpoint`. Ollama always skips key lookup.

## Choose a provider

Set a default provider and an explicit model supported by your account. For example, with `OPENAI_API_KEY` already in Neovim's environment:

```lua
require("autopilot").setup({
  provider = "openai",
  model = "gpt-4.1-mini",
})
```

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

Autopilot preserves an empty suffix at the end of the file. If the suffix starts with `)`, `]` or `}`, Autopilot adds that character to your [stop sequences](docs/generation.md#stop) unless it is already listed. Custom endpoints receive the same buffer context as other providers, so use a server you trust.

With `custom`, `auto` always uses chat. Autopilot sends requests to the exact URL you configure. Switching modes leaves that URL unchanged. If your server uses separate paths, configure the matching endpoint and mode together in `setup()` or a [filetype override](#choose-a-provider-by-filetype).

[Back to top](#autopilotnvim)

## Choosing a completion mode

All three settings show inline suggestions. Set `mode` in `setup()` or in a filetype override.

| Mode                         | Providers                                             | How it works                                                                                                                                                       |
| ---------------------------- | ----------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `"chat"`                     | All                                                   | Autopilot marks the cursor in the surrounding text and asks the model to return only the insertion. This works well for prose and models that follow instructions. |
| `"auto"` (default)           | All                                                   | Use FIM when local Ollama reports the `insert` capability. Otherwise use chat with the same provider and model.                                                    |
| `"fim"` (fill-in-the-middle) | Ollama and [compatible custom endpoints](#custom-fim) | The model receives the text on each side of the cursor separately. Try this for code if chat suggestions repeat what you already typed.                            |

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

These options apply to every chat provider, including chat selected by `auto`. They leave FIM requests unchanged. Examples and labels add prompt tokens outside the [context window](#context-window). Autopilot does not remove repeated prefixes.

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

## Context window

By default, Autopilot sends up to **4,096 characters** from the current buffer in both chat and FIM modes. It reserves 3,072 before the cursor and 1,024 after it. If one side is shorter, the other gets the unused space. At the end of a file, all 4,096 characters can come from before the cursor.

```lua
require("autopilot").setup({
  provider = "ollama",
  model = "qwen2.5-coder:7b",
  context_window = 4096, -- default
  context_ratio = 0.75,  -- default share before the cursor
  models_by_filetype = {
    markdown = {
      provider = "ollama",
      model = "hence-mini",
      context_window = 8192,
    },
  },
})
```

Each filetype inherits any omitted context settings. Set `context_window` to a positive integer and `context_ratio` to a number from 0 to 1. A ratio of `0.5` splits the budget evenly. Smaller windows can reduce prompt processing time. Larger windows may include more distant definitions or private text.

The budget counts Unicode code points, including newlines. It excludes chat instructions and does not change the model's token limit. Autopilot keeps the text closest to the cursor, even on very long lines.

[Back to top](#autopilotnvim)

## Sensitive files

Autopilot checks the buffer path before collecting completion text. By default, `allow_sensitive_files = false` blocks these names and globs for every provider, including Ollama.

```text
.env  .env.*  *.pem  *.key  *.p12  *.pfx  id_rsa  id_ed25519
credentials.json  secrets.json  secrets.yaml  secrets.yml
.netrc  .npmrc  .git-credentials  *.tfvars
```

Filetype exclusions take precedence. In particular, allowing a filename alone does not enable the `dotenv` filetype. See [how to enable dotenv with Ollama](#use-ollama-for-all-sensitive-files).

### Allow one sensitive file with a local model

This example uses OpenAI for ordinary files. Only the project's `config/credentials.json` gets a local exception. Other files named `credentials.json` stay blocked.

```lua
require("autopilot").setup({
  provider = "openai",
  model = "gpt-4.1-mini",
  extra_sensitive_patterns = { "private/**", "*.secret" },
  allow_sensitive_files = {
    { path = "config/credentials.json", ollama_model = "qwen2.5-coder:7b" },
  },
})
```

### Use Ollama for all sensitive files

Set `allow_sensitive_files.ollama_model` to send every eligible sensitive buffer to local Ollama, including matches from `extra_sensitive_patterns`. This opts in even for private keys and production credentials. For narrower access, use the [single-file option](#allow-one-sensitive-file-with-a-local-model).

```lua
require("autopilot").setup({
  provider = "openai",
  model = "gpt-4.1-mini",
  exclude = { "gitcommit", "gitrebase" }, -- allow the dotenv filetype
  models_by_filetype = {
    dotenv = { provider = "ollama", model = "qwen2.5-coder:7b" },
  },
  extra_sensitive_patterns = { "private/**" },
  allow_sensitive_files = {
    ollama_model = "qwen2.5-coder:7b",
    overrides = {
      [".env"] = "qwen2.5-coder:3b",
      ["credentials.json"] = "qwen2.5-coder:1.5b",
    },
  },
})
```

Here, `.env.production` uses 7B while `.env` uses 3B. Optional overrides match sensitive files only, in order of absolute path, project-relative path, then filename. Ordinary files keep their usual provider. If Ollama fails, Autopilot never retries with a cloud provider.

Filetype exclusions still win. The example removes the default `dotenv` exclusion and routes that filetype to Ollama even when the filename does not match a blocking pattern. Local completion shares text with the Ollama process. Use a trusted local server and locally installed models.

### Matching rules and exceptions

- An `ollama_model` entry overrides filetype and default providers. If Ollama fails, there is no cloud fallback.
- A string exception such as `allow_sensitive_files = { ".env.example" }` uses normal provider selection, **which can send text to the cloud**. A local model entry takes priority over a matching string.
- Exceptions are exact and case-sensitive. A bare filename matches in every directory. Paths containing `/` are relative to the nearest Git root, or Neovim's working directory outside Git. Use an absolute path to limit an exception to one checkout. Wildcards only work in blocking patterns.
- Blocking patterns ignore case. A relative pattern such as `private/**` matches at any directory depth. A symlink to a blocked target stays blocked even with a list exception.
- `allow_sensitive_files = true` turns off all filename checks. Filetype exclusions and `vim.b.autopilot_disable` still take precedence, including the default `dotenv` exclusion.

These rules check paths only. They cannot identify secrets in unnamed buffers or ordinary source files.

## Privacy and limits

- Entering Insert mode, moving or typing can send unsaved text around the cursor to the selected provider. This may include secrets and incur charges. Review the provider's retention policy. Set `vim.b.autopilot_disable = true` before entering sensitive buffers. Filetype exclusions depend on correct detection. Special, read-only and unmodifiable buffers are skipped.
- The [context window](#context-window) limits the current buffer text sent per request. Paths and other buffers are omitted. Keys, URLs and prompts travel via stdin. Avoid credentials in URLs. The engine ignores curl configuration files, does not follow redirects and reports generic errors without response bodies.
- Requests time out after 20 seconds. Cancellation stops local work and stale replies are discarded. A server may continue processing a request already received.
- Text only, with one suggestion up to 16 KiB. Chat models can repeat context or return Markdown. Review suggestions before accepting. Multiline previews use virtual lines and may differ from the final layout mid-line.

[Back to top](#autopilotnvim)

## Troubleshooting

| Symptom                              | What to check                                                                                                                                                                     |
| ------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| No suggestion appears                | Run `:checkhealth autopilot`, then `:messages`. Retry a failed download with `:AutopilotInstall`. Try a writable, ordinary buffer in Insert mode with the completion menu closed. |
| Only one filetype fails              | Run `:set filetype?` and check `exclude`, `vim.b.autopilot_disable` and [blocked paths](#sensitive-files).                                                                        |
| Wrong model or provider              | Check the exact [filetype key](#choose-a-model-by-filetype) and any [sensitive-file override](#matching-rules-and-exceptions).                                                    |
| Ollama is unavailable or returns 404 | Run `ollama list`, start the service if needed, and verify the exact model tag.                                                                                                   |
| Code repeats what you typed          | Check [automatic FIM detection](#automatic-mode-selection). Restart Neovim if you replaced a model under the same tag.                                                            |
| A shortcut does nothing              | Inspect the binding with `:verbose imap <M-a>` or the key you configured.                                                                                                         |
| Local completions are slow           | Try a smaller [context window](#context-window). Check loaded models with `ollama ps`.                                                                                            |

### Ollama connection and empty responses

Autopilot connects to Ollama at `http://127.0.0.1:11434` without credentials, proxies or cloud fallback. Tags containing `cloud` are rejected. Use a trusted local daemon with locally stored weights. The plugin cannot control upstream routing by a server. If unavailable, check the service and port. A 404 usually means the exact model tag needs to be pulled.

Autopilot sends `"think": false` with every Ollama completion request to keep inline completions fast. No extra Neovim configuration is needed. If a model produces only thinking output and leaves `message.content` empty, Autopilot reports `Missing or oversized completion`. To check how your model responds with thinking disabled, run `ollama run hence-mini --think=false` using your installed model tag.

## Multiple buffers and Neovim sessions

Within one Neovim process, all buffers share one Autopilot engine. Switching from one README to another cancels the pending request for the previous buffer. Both use `hence-mini` in the [filetype example](#choose-a-model-by-filetype).

Each separate Neovim process starts its own engine on the first completion request. Both engines use the same local Ollama server. Closing one editor or cancelling its request leaves the other editor's request alone.

Ollama can reuse a loaded model across sessions. If one editor requests Markdown and the other requests Python, Ollama may keep both models loaded if memory permits. Simultaneous requests can run in parallel or wait in a queue, depending on [Ollama's concurrency settings](https://docs.ollama.com/faq#how-does-ollama-handle-concurrent-requests). Run `ollama ps` to see which models are loaded.

[Back to top](#autopilotnvim)

## Development and offline demo

GitHub Actions runs formatting, lint, Rust tests and both integration suites on branch pushes and pull requests. Run `nix develop -c bash scripts/lint.sh` for the same lint checks as CI and the commit hook.

Record user-facing changes under **Unreleased** in the [changelog](https://github.com/vimlinuz/autopilot.nvim/blob/main/CHANGELOG.md). When bumping the version, move those entries under a dated version heading, link the release and update the comparison link for **Unreleased**.

To release, bump the package version in `Cargo.toml`, run `nix develop -c cargo check` to refresh `Cargo.lock`, and merge both files into `main`. After checks pass, CI publishes the engine to crates.io, tags the tested commit as `v<version>`, and creates a GitHub release with generated notes. The Release binaries workflow builds all five platform binaries from that tag and attaches them with SHA-256 checksums. To retry missing assets, run **Release binaries** manually with the existing tag. Pushes with an unchanged version skip publication.

For the first release, set the Actions secret `CARGO_REGISTRY_TOKEN` to a short-lived crates.io token with permission to publish new crates. In **Actions → CI and release → Run workflow**, select `main` and enable the release option. Then configure [Trusted Publishing](https://crates.io/docs/trusted-publishing/) for `vimlinuz/autopilot.nvim` and workflow `ci.yml` on crates.io, delete the secret and revoke the token.

If GitHub release creation fails after upload, rerun the failed job on the original commit. CI checks the published crate’s commit before resuming.

Run `git config --local core.hooksPath .githooks` once per clone to enable the pre-commit hook. It formats and restages changed files with treefmt (`nix fmt`), then runs Clippy, Luacheck, Ruff, Statix and Deadnix on the staged snapshot. If a file has both staged and unstaged edits, the hook stops before formatting.

Use `nix fmt` to format the project. Treefmt runs rustfmt for Rust, StyLua for Lua, Ruff for Python, nixfmt for Nix and Prettier for Markdown, JavaScript, TypeScript, CSS, JSON and YAML. See the [website checks](https://github.com/vimlinuz/autopilot.nvim/blob/main/website/README.md#checks) for site dependencies and lint commands. For Rust alone, run `nix develop -c cargo fmt --all`.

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
nix develop -c nvim --clean --headless -c "luafile tests/completion.lua"
nix develop -c nvim --clean --headless -l tests/runtime.lua
nix develop -c nvim --clean --headless -l tests/install.lua
nix fmt
nix flake check
```

The editor test demonstrates debouncing, exclusions, cancellation, multiline preview, cached suggestion cycling, the position indicator and staged acceptance against the Nix binary. The adapter tests route the Cargo binary's curl calls to a mock server. To restore project-local Codex skills from the tracked lock, run `nix develop -c skills install --frozen-lockfile`. Downloaded skill directories stay ignored.

[Back to top](#autopilotnvim)
