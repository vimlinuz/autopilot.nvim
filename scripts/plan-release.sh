#!/usr/bin/env bash
set -euo pipefail

package_version() {
    python3 -c 'import sys, tomllib; print(tomllib.load(sys.stdin.buffer)["package"]["version"])'
}

version=$(package_version <Cargo.toml)
if [[ -n ${BEFORE:-} ]]; then
    previous=$(git show "$BEFORE:Cargo.toml" | package_version)
    if [[ $previous == "$version" ]]; then
        echo "Version unchanged at $version"
        exit 0
    fi
fi

tag="v$version"
if git show-ref --verify --quiet "refs/tags/$tag" && [[ $(git rev-list -1 "refs/tags/$tag") != "$GITHUB_SHA" ]]; then
    echo "$tag already points to another commit" >&2
    exit 1
fi

# A retry after a successful upload must release the same source commit.
crate="autopilot-nvim-$version"
archive="$RUNNER_TEMP/$crate.crate"
status=$(curl -sSL --retry 3 -o "$archive" -w '%{http_code}' "https://static.crates.io/crates/autopilot-nvim/$crate.crate")
case "$status" in
    200)
        published=$(tar -xOzf "$archive" "$crate/.cargo_vcs_info.json" | jq -er '.git.sha1')
        if [[ $published != "$GITHUB_SHA" ]]; then
            echo "$crate was published from a different commit" >&2
            exit 1
        fi
        ;;
    403|404)
        echo "upload=true" >>"$GITHUB_OUTPUT"
        if [[ $HAS_TOKEN != true ]]; then
            echo "oidc=true" >>"$GITHUB_OUTPUT"
        fi
        ;;
    *)
        echo "Unexpected registry response $status" >&2
        exit 1
        ;;
esac
echo "tag=$tag" >>"$GITHUB_OUTPUT"
