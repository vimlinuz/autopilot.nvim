# Install

You need Neovim 0.10+ and curl 8.4+ on your PATH. On Linux and macOS (x86-64 or ARM64) and Windows (x86-64), you can use a prebuilt engine without installing Rust. Linux builds target glibc.

## With lazy.nvim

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

Run `:checkhealth autopilot` to see the selected engine and curl version. Then [start a local model](install.md#try-a-local-model) or [configure an API provider](providers.md#choose-a-provider). With lazy.nvim, edit `opts` instead of calling `setup()` a second time.

## With another plugin manager

Install `vimlinuz/autopilot.nvim` and call `require("autopilot").setup({ model = "qwen2.5-coder:1.5b" })`. The first setup downloads the engine in the background if needed. Wait for the installation message before requesting a completion.

## How engine selection works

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

## Offline or manual installation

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

> **Privacy:** Entering Insert mode can send unsaved text to your selected provider. Autopilot [blocks common sensitive filenames](privacy.md#sensitive-files) by default. It cannot detect secrets inside ordinary files.

## Try a local model

[Install Ollama](https://ollama.com/download). If the service is not already running, start `ollama serve` in a separate terminal. Run these commands to download the example model and confirm its exact tag.

```sh
ollama pull qwen2.5-coder:1.5b
ollama list
```

If you used the lazy.nvim example above, [verify your first completion](#verify-your-first-completion). For a manual checkout, add the following to `init.lua` and restart Neovim.

```lua
-- Omit this line if a plugin manager already loads the checkout.
vim.opt.runtimepath:prepend("/absolute/path/to/autopilot.nvim")
require("autopilot").setup({
  provider = "ollama",
  model = "qwen2.5-coder:1.5b",
})
```

Prefer an API? Skip Ollama and [configure a provider](providers.md#choose-a-provider).

## Verify your first completion

1. Open a new file with `:edit autopilot-test.lua`. Run `:set filetype?` and check that Neovim reports `lua`.
2. Run `:Autopilot status` before typing. For the example above, expect `ollama` and `qwen2.5-coder:1.5b`. If another model appears, check the [active overrides](runtime.md#choose-a-scope).
3. Enter Insert mode and type the function header below. Press Enter and pause on the next line.

```lua
local function double(x)
```

A model might suggest `return x * 2`. The exact text varies. Press **Alt-w** to accept the first word, then **Alt-a** to keep the rest or **Alt-e** to dismiss it. Try the [interactive demo](https://vimlinuz.github.io/autopilot.nvim/#try-a-completion) to practice the shortcuts.

If the preview stays empty, [check the engine, buffer and provider](troubleshooting.md#trace-a-missing-completion).
