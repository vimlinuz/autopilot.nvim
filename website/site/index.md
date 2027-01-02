# Introduction

Autopilot suggests code as you type in Neovim 0.10+. Install a prebuilt engine with lazy.nvim and run a model locally with Ollama or connect an API provider. You can choose a different model for each filetype.

[Install Autopilot →](./install.md) · [Browse configuration](./configuration.md)

## Try a completion

The dimmed text is a suggestion. Accept one word, then a line, or take the rest in one go. This simulation runs entirely in your browser.

<Completion />

In Neovim, pause in Insert mode to request a suggestion. Use [keymaps](./keymaps.md) to change the shortcuts or [cycle through alternatives](./multiple-suggestions.md) before accepting.

## From the demo to Neovim

1. [Install the engine](install.md) and run `:checkhealth autopilot` to check which executable Neovim found.
2. [Start Ollama](install.md#try-a-local-model) or [connect an API provider](providers.md#choose-a-provider).
3. [Test a Lua completion](install.md#verify-your-first-completion). If nothing appears, [trace the request](troubleshooting.md#trace-a-missing-completion) before changing settings.

## Choose a model

Start with [a local coding model](./install.md#try-a-local-model). If you also write prose, [route Markdown to a writing model](./providers.md) while keeping your coding model for Lua. Use the [model picker](./runtime.md#open-the-picker) to try a different model in a single buffer.

## Control what gets sent

Entering Insert mode can send unsaved buffer text to the selected provider. Check [sensitive file rules](./privacy.md) before editing credentials. Adjust the [context window](./context.md) to limit how much text surrounds the cursor in each request.
