# autopilot-nvim

This is the Rust engine for [autopilot.nvim](https://github.com/vimlinuz/autopilot.nvim). It runs as a subprocess of Neovim and requests inline completions from Ollama or a configured API provider.

Install curl 8.4+ and Rust 1.88+, then run

```sh
cargo install --locked autopilot-nvim
```

Install the Lua plugin separately with your Neovim plugin manager. Check that `:echo exepath('autopilot-nvim')` returns a path, then follow the [setup guide](https://vimlinuz.github.io/autopilot.nvim/).

Entering Insert mode can send unsaved text to your selected provider. Review your provider and privacy settings before editing sensitive files.
