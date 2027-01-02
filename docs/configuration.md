# Configuration

Call `setup()` once with the settings you need. Each full example below is an alternative configuration. Combine the relevant fields in one table.

| Option                                     | Default                                                         | Purpose                                                                                                                 |
| ------------------------------------------ | --------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------- |
| `provider` _string_                        | `"ollama"`                                                      | [Choose a provider](providers.md#choose-a-provider)                                                                     |
| `model` _string_                           | Required for the default route                                  | Model tag or API model ID                                                                                               |
| `model_picker` _table_                     | `{ model_scope = "buffer" }`                                    | [Choose the default scope for model selection and reset](runtime.md#choose-a-scope)                                     |
| `models_by_filetype` _table_               | `{}`                                                            | [Override the model](providers.md#choose-a-model-by-filetype) or [provider](providers.md#choose-a-provider-by-filetype) |
| `mode` _string_                            | `"auto"`                                                        | [Choose between FIM and chat](modes.md#choosing-a-completion-mode)                                                      |
| `chat` _table_                             | `{ context_order = "prefix_first", include_examples = false }`  | [Change chat context order and add examples](modes.md#chat-prompts)                                                     |
| `fim` _table_                              | `{ language_hint = false, indentation_hint = false }`           | [Add language and indentation hints to FIM requests](modes.md#fim-hints)                                                |
| `stream` _boolean_                         | `true`                                                          | [Show suggestions as they arrive](configuration.md#streaming-completions)                                               |
| `options` _table_                          | Provider and mode defaults                                      | [Generation parameters by provider and filetype](generation.md)                                                         |
| `completion`                               | Autopilot ghost text only                                       | [Blink.cmp, nvim-cmp and native LSP](configuration.md#completion-interfaces)                                            |
| `n_completions` _integer_                  | `1`                                                             | [Maximum cached suggestions at the cursor](configuration.md#multiple-suggestions)                                       |
| `context_window` _integer_                 | `4096`                                                          | [Characters around the cursor](context.md#context-window)                                                               |
| `context_ratio` _number_                   | `0.75`                                                          | Share reserved for text before the cursor                                                                               |
| `debounce_ms` _integer_                    | `350`                                                           | Wait after typing or moving before requesting a completion                                                              |
| `throttle_ms` _integer_                    | `1000`                                                          | [Minimum time between completion requests](configuration.md#debounce-and-throttle)                                      |
| `stream_animation` _table_                 | `{ enabled = true, duration = 80, fps = 30 }`                   | [Smooth text reveal](configuration.md#streaming-completions)                                                            |
| `accept_animation` _table_                 | `{ enabled = true, duration = 160, fps = 60 }`                  | [Syntax color sweep](configuration.md#acceptance-animation)                                                             |
| `spinner` _boolean, string or table_       | `true`                                                          | [Animate pending requests](configuration.md#spinner)                                                                    |
| `mappings` _table_                         | [Default shortcuts](keymaps.md#keymaps)                         | Customize Insert mode keys                                                                                              |
| `exclude` _string list_                    | `gitcommit`, `gitrebase`, `dotenv`                              | Skip these filetypes                                                                                                    |
| `allow_sensitive_files` _boolean or table_ | `false`                                                         | [Control sensitive file exceptions](privacy.md#sensitive-files)                                                         |
| `extra_sensitive_patterns` _string list_   | `{}`                                                            | Additional filename or path globs to block                                                                              |
| `endpoint` _string_                        | Unset                                                           | [Custom provider URL](providers.md#custom-endpoint)                                                                     |
| `api_key` _function_                       | [Provider environment variable](providers.md#choose-a-provider) | Optional key callback for API providers                                                                                 |
| `auto_install` _boolean_                   | `true`                                                          | Download the first managed engine during setup if no external engine is selected                                        |
| `auto_update` _boolean_                    | `true`                                                          | Download a matching version during setup when another managed version exists                                            |
| `binary` _string_                          | `"autopilot-nvim"`                                              | Engine executable name or absolute path                                                                                 |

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

![Qwen generates three Rust suggestions. The counter moves from 3/3 to 2/3 and back without another request, then disappears on acceptance.](demos/multiple-suggestions.gif)

[Try the Qwen demo, customize the keys and learn how caching works](multiple-suggestions.md)

### Streaming completions

![A Rust completion streams in as ghost text. Alt-a reveals syntax colors from left to right, followed by a slow replay.](demos/smooth-streaming.gif)

The demo shows streaming and [acceptance](configuration.md#acceptance-animation) at normal speed, then replays the color sweep five times slower. It uses Neovim preview and highlight updates from a simulated slow API response. Colors are illustrative.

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

**Waiting** appears only when [debounce](configuration.md#debounce-and-throttle) has elapsed and throttling still delays the request. It updates every 300 ms. Setting `throttle_ms = 0` skips this phase.

**Generating** takes over immediately when a queued request starts. If no waiting indicator was visible, Autopilot waits 180 ms to avoid flashing on fast replies. Built-in themes update every 100 ms. The spinner disappears when the first preview arrives, the request finishes or you cancel it. Streaming previews have no trailing symbols.

#### Custom animation

[Try a six-character Japanese spinner](events.md#six-character-japanese-spinner) that scrolls katakana across the end of the line.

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
