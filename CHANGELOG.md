# Changelog

## [Unreleased]

### Added

- Autopilot can download the matching engine and verify its SHA-256 checksum without a Rust toolchain. A configured `binary` or an existing `autopilot-nvim` on PATH takes precedence.
- Use `:AutopilotInstall`, `:AutopilotUpdate` and `:AutopilotUninstall` to manage downloaded engines. Run `:checkhealth autopilot` to diagnose installation problems.
- Set `auto_install = false` and `auto_update = false` to disable automatic downloads and updates.

### Fixed

- Plugin manager build hooks now wait for background engine verification to finish before returning.

## [0.1.0] - 2027-01-02

### Added

- Inline completions for Neovim 0.10+ with word, line and full suggestion acceptance.
- Local Ollama and remote API providers, with model and provider selection by filetype.
- Support for fill-in-the-middle completions on compatible custom endpoints.
- The Rust engine is available on [crates.io](https://crates.io/crates/autopilot-nvim/0.1.0). Prebuilt engines and SHA-256 checksums were later added to the release for Linux (glibc) and macOS on x86-64 and ARM64, and Windows on x86-64.

[Unreleased]: https://github.com/vimlinuz/autopilot.nvim/compare/v0.1.0...main
[0.1.0]: https://github.com/vimlinuz/autopilot.nvim/releases/tag/v0.1.0
