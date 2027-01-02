# Development and offline demo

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
