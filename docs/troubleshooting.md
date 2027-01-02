# Troubleshooting

## Trace a missing completion

1. **Check the engine.** Run `:checkhealth autopilot`. If the reported executable is unexpected, check your `binary` setting and run `:echo exepath("autopilot-nvim")`. An engine on PATH takes priority over a [managed download](install.md#how-engine-selection-works).
2. **Check the buffer.** Run `:Autopilot status` in the file where suggestions failed. This sends no buffer text. If the file is blocked, try a new Lua file with sample code before changing any [privacy rules](privacy.md).
3. **Check the provider.** Compare the reported model with `ollama list` for local use. For an API, confirm that Neovim inherited the [provider key](providers.md#choose-a-provider). For example, `:echo !empty($OPENAI_API_KEY)` prints `1` when a key is present without revealing its value.
4. **Retry once.** Type in Insert mode, pause, then inspect `:messages`. If a preview appeared but you could not accept it, [check the mapping](keymaps.md#resolve-a-shortcut-conflict).

## Common symptoms

| Symptom                              | What to check                                                                                                                                                                     |
| ------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| No suggestion appears                | Run `:checkhealth autopilot`, then `:messages`. Retry a failed download with `:AutopilotInstall`. Try a writable, ordinary buffer in Insert mode with the completion menu closed. |
| Only one filetype fails              | Run `:set filetype?` and check `exclude`, `vim.b.autopilot_disable` and [blocked paths](privacy.md#sensitive-files).                                                              |
| Wrong model or provider              | Check the exact [filetype key](providers.md#choose-a-model-by-filetype) and any [sensitive-file override](privacy.md#matching-rules-and-exceptions).                              |
| Ollama is unavailable or returns 404 | Run `ollama list`, start the service if needed, and verify the exact model tag.                                                                                                   |
| Code repeats what you typed          | Check [automatic FIM detection](modes.md#automatic-mode-selection). Restart Neovim if you replaced a model under the same tag.                                                    |
| A shortcut does nothing              | Inspect the binding with `:verbose imap <M-a>` or the key you configured.                                                                                                         |
| Local completions are slow           | Try a smaller [context window](context.md#context-window). Check loaded models with `ollama ps`.                                                                                  |

### Ollama connection and empty responses

Autopilot connects to Ollama at `http://127.0.0.1:11434` without credentials, proxies or cloud fallback. Tags containing `cloud` are rejected. Use a trusted local daemon with locally stored weights. The plugin cannot control upstream routing by a server. If unavailable, check the service and port. A 404 usually means the exact model tag needs to be pulled.

Autopilot sends `"think": false` with every Ollama completion request to keep inline completions fast. No extra Neovim configuration is needed. If a model produces only thinking output and leaves `message.content` empty, Autopilot reports `Missing or oversized completion`. To check how your model responds with thinking disabled, run `ollama run hence-mini --think=false` using your installed model tag.

## Multiple buffers and Neovim sessions

Within one Neovim process, all buffers share one Autopilot engine. Switching from one README to another cancels the pending request for the previous buffer. Both use `hence-mini` in the [filetype example](providers.md#choose-a-model-by-filetype).

Each separate Neovim process starts its own engine on the first completion request. Both engines use the same local Ollama server. Closing one editor or cancelling its request leaves the other editor's request alone.

Ollama can reuse a loaded model across sessions. If one editor requests Markdown and the other requests Python, Ollama may keep both models loaded if memory permits. Simultaneous requests can run in parallel or wait in a queue, depending on [Ollama's concurrency settings](https://docs.ollama.com/faq#how-does-ollama-handle-concurrent-requests). Run `ollama ps` to see which models are loaded.
