# Changelog

## [0.4.0](https://github.com/vimlinuz/autopilot.nvim/compare/v0.3.0...v0.4.0) (2027-01-02)


### Features

* **completion:** adapt debounce to typing speed and special edits ([fd68070](https://github.com/vimlinuz/autopilot.nvim/commit/fd680701efb58d1a0cb3d0bce911eabe0fa5e6d6))
* **completion:** allow independent throttle intervals per provider ([8981e22](https://github.com/vimlinuz/autopilot.nvim/commit/8981e2260a5d4a738ddd4aeb576eb14ddee6375a))
* **completion:** expose a manual inline trigger that skips debounce ([591d7f0](https://github.com/vimlinuz/autopilot.nvim/commit/591d7f06be6762cf3e62721bc8bcb0dd62e5a08c))
* **context:** add optional Tree-sitter and hybrid selection ([e1562b9](https://github.com/vimlinuz/autopilot.nvim/commit/e1562b9f789ab3be346ab0a757812216a5e8b293))

## [0.3.0](https://github.com/vimlinuz/autopilot.nvim/compare/v0.2.0...v0.3.0) (2027-01-02)


### Features

* **completion:** reuse matching inline suggestions as users type ([e3878a5](https://github.com/vimlinuz/autopilot.nvim/commit/e3878a53b7501d3d6c158801747e6454c74780e4))


### Bug Fixes

* **nix:** provide AWS-LC and pkg-config for the TLS build ([62185b9](https://github.com/vimlinuz/autopilot.nvim/commit/62185b9adf9b68bb36a23a76a0de23b5be42d57e))


### Performance Improvements

* **opencode:** reuse the HTTP client for local sessions ([b47a336](https://github.com/vimlinuz/autopilot.nvim/commit/b47a336bc358149fd2152fa3ae00d20a8ff15055))
* **transport:** reuse HTTP connections for provider requests ([fd02a8d](https://github.com/vimlinuz/autopilot.nvim/commit/fd02a8da3c7d33c4640c9525c48cfe4190cbc43b))

## [0.2.0] - 2027-01-02

### Added

- Mistral and DeepSeek support chat and native fill-in-the-middle completions.
- Use OpenCode Console and Go models or stream completions through a private OpenCode server with local models and reasoning variants.
- Completion status shows the time to first text.
- The plugin checks engine protocol compatibility before sending completion requests.
- Autopilot can download the matching engine and verify its SHA-256 checksum without a Rust toolchain. A configured `binary` or an existing `autopilot-nvim` on PATH takes precedence.
- Use `:AutopilotInstall`, `:AutopilotUpdate` and `:AutopilotUninstall` to manage downloaded engines. Run `:checkhealth autopilot` to diagnose installation problems.
- Set `auto_install = false` and `auto_update = false` to disable automatic downloads and updates.

### Fixed

- Accepting suggestions reuses existing closing brackets and matching multiline text. Partial acceptance preserves the remaining replacement range.
- Plugin manager build hooks now wait for background engine verification to finish before returning.

## [0.1.0] - 2027-01-02

### Added

- Inline completions for Neovim 0.10+ with word, line and full suggestion acceptance.
- Local Ollama and remote API providers, with model and provider selection by filetype.
- Support for fill-in-the-middle completions on compatible custom endpoints.
- The Rust engine is available on [crates.io](https://crates.io/crates/autopilot-nvim/0.1.0). Prebuilt engines and SHA-256 checksums were later added to the release for Linux (glibc) and macOS on x86-64 and ARM64, and Windows on x86-64.

[0.2.0]: https://github.com/vimlinuz/autopilot.nvim/releases/tag/v0.2.0
[0.1.0]: https://github.com/vimlinuz/autopilot.nvim/releases/tag/v0.1.0
