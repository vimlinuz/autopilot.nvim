# Runtime commands

[Back to the README](../README.md) · [Filetype settings](../README.md#choose-a-model-by-filetype) · [Sensitive files](../README.md#sensitive-files)

Run `:Autopilot status` in the buffer you want to diagnose. It shows the filetype, effective provider, model, mode, sensitive-file policy, request state and last latency. Checking status sends no requests.

## Open the picker

Run `:Autopilot models` to search all configured providers. Selecting a row changes both provider and model for **the current buffer by default**. Cancelling keeps your current settings.

The combined picker queries their catalogs in parallel using your existing credentials and sends no buffer text. Each row shows the provider and model ID. Unavailable providers are skipped with a warning. For custom endpoints, the list includes the resolved route’s model ID. Selecting a remote model from a local buffer asks for confirmation before switching.

With Telescope installed, type to filter and press Enter to select. Otherwise Autopilot opens a scratch buffer. Use `j` and `k` to move, `/` to search, Enter to select and `q` or Esc to close. Both pickers show the target scope in the title.

```lua
vim.keymap.set("n", "<leader>ap", "<cmd>Autopilot models<CR>", { desc = "Autopilot picker" })
```

## Choose a scope

Set `model_picker.model_scope` to control both `:Autopilot models` and `:Autopilot reset`. The default is `"buffer"`. For example, to share picks across files of the same type, use the following setup.

```lua
require("autopilot").setup({
  provider = "ollama",
  model = "qwen2.5-coder:7b",
  model_picker = {
    model_scope = "filetype", -- "buffer" | "filetype" | "global"
  },
})
```

Pass a scope to override the default for one command. Use Tab to complete scope names.

| Pick a model                 | Clear the override          | Affected buffers                                                      |
| ---------------------------- | --------------------------- | --------------------------------------------------------------------- |
| `:Autopilot models buffer`   | `:Autopilot reset buffer`   | Current buffer only                                                   |
| `:Autopilot models filetype` | `:Autopilot reset filetype` | Current and future buffers with the same Neovim filetype              |
| `:Autopilot models global`   | `:Autopilot reset global`   | All buffers in this Neovim session unless a narrower override applies |

**A narrower override wins.** Autopilot checks sensitive-file rules first, then buffer, filetype, global, `models_by_filetype` and finally your default model. Each pick carries the selected provider’s route settings, including mode, key callback and generation options. Filetype commands require a nonempty `:set filetype?` value.

For example, pick a global model, then pick a filetype model in Rust. All Rust buffers now use the Rust pick unless they have a buffer override. Run `:Autopilot reset filetype` in Rust to fall back to the global pick. Run **`:Autopilot reset all`** to clear every runtime override and return to your setup.

Selections last until you reset them, call setup again or exit Neovim. Buffer overrides also clear on rename, filetype change or buffer wipe. Switching cancels pending work and clears the old suggestion. Use `:Autopilot status` to compare **Model source** with **Picker scope** if a broader pick seems to have no effect.

## Try a model in one buffer

```vim
:Autopilot model qwen2.5-coder:7b
:Autopilot mode auto
:Autopilot status
```

Enter Insert mode to try a completion. These direct commands always create a buffer override, regardless of the picker default.

| Command                                                        | Effect                                                                          |
| -------------------------------------------------------------- | ------------------------------------------------------------------------------- |
| `:Autopilot model MODEL`                                       | Keep the current provider and change its model.                                 |
| `:Autopilot mode auto\|chat\|fim`                              | Force FIM on Ollama or a [compatible custom endpoint](../README.md#custom-fim). |
| `:Autopilot reset buffer`                                      | Remove the buffer override and use the next applicable route.                   |
| `:Autopilot enable`, `:Autopilot disable`, `:Autopilot toggle` | Control completions across this Neovim session. File exclusions still apply.    |

The Ollama picker uses curl on Neovim's PATH to query `http://127.0.0.1:11434/api/tags` and presents names through Telescope or a built-in floating buffer. You can enter a model directly if curl is unavailable.

## Switch providers

For example, suppose Rust uses Ollama, Markdown uses OpenAI and Python uses Anthropic. In a Rust buffer, run `:Autopilot models buffer`, choose an OpenAI model and confirm the switch. Other Rust buffers still use Ollama.

The picker asks before switching from Ollama to an API because subsequent completions can send buffer context to that provider.

Autopilot also asks before leaving a custom endpoint for another API and before applying any non-Ollama model to a filetype or globally. Those scopes can affect files you open later. If resetting would restore an API from a local override, Autopilot leaves the overrides in place. Review the scope before confirming with a command such as `:Autopilot! reset global`. The bang skips confirmation for model picks too. Blocked files and pinned sensitive routes keep their protections even with `!`.

The provider list comes from your default provider and `models_by_filetype`. When several routes use the same provider, Autopilot keeps the active settings if possible, then prefers the current filetype, the global default, and finally the first matching filetype alphabetically. This includes its key callback and generation settings.

The picker queries configured providers using curl and the existing key callback or [environment key](../README.md#choose-a-provider). It sends no buffer contents. Ollama lists installed local models. OpenAI, Groq, OpenRouter, Anthropic and Gemini use their model catalogs. Some catalogs include models that cannot generate chat completions. For custom endpoints or failed discovery, use `:Autopilot model MODEL` to enter a model ID for the active provider.

## Compare open buffers

Run `:Autopilot status all` to see which provider and model each open file would use. The asterisk marks your current buffer.

```text
Autopilot
Buf  File       Filetype  Status   Provider  Model             Source      Request
*1   main.rs    rust      Enabled  ollama    qwen2.5-coder:7b  Filetype    Idle
2    README.md  markdown  Enabled  ollama    hence-mini        Configured  Idle
3    app.py     python    Enabled  openai    gpt-4.1-mini      Buffer      Idle
4    .env       dotenv    Blocked  -         -                 Blocked     Idle
```

The table includes loaded, listed file buffers in this Neovim session, even when hidden. It skips terminals, help windows and unlisted buffers. Use the buffer number to distinguish files with the same name. A blocked file has no provider or model. A pinned file shows its sensitive-file model.

The command reads local state without switching buffers or contacting providers. For more detail, use `:buffer 2` to open the second buffer in this example, then run `:Autopilot status`.

## Read the status

Ollama auto mode shows the actual mode after a successful completion. FIM support stays unknown until the engine has seen capability metadata for that model. Forcing FIM does not check support. API providers use chat in auto mode.

For `custom`, FIM support stays `Unknown` because Autopilot cannot detect whether the server uses the suffix. The mode command keeps the configured endpoint URL.

Latency measures dispatch through the final response, including any capability lookup. It excludes debounce and throttle waits. The last result appears when the most recent successful request matches the current provider, model and configured mode. Rebuild the Rust engine along with updating Lua to see Ollama mode details.
