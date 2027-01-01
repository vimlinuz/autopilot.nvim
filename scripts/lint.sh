#!/usr/bin/env bash
set -euo pipefail

cargo clippy --locked --all-targets --all-features -- -D warnings
luacheck lua tests
ruff check tests
statix check
deadnix --fail .
