#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

# Keep incomplete downloads out of packpath. On failure only remove the
# staging directory created by this invocation, never an existing checkout.
staging=
cleanup() {
  if [[ -n "$staging" ]]; then rm -rf -- "$staging"; fi
}
trap cleanup EXIT

install_dependency() {
  local repository="$1" revision="$2"
  local directory=".tests/site/pack/deps/start/${repository##*/}"
  if [[ ! -e "$directory" && ! -L "$directory" ]]; then
    mkdir -p "${directory%/*}"
    staging=$(mktemp -d .tests/install.XXXXXXXX)
    local checkout="$staging/${repository##*/}"
    git init -q "$checkout"
    git -C "$checkout" remote add origin "https://github.com/$repository.git"
    timeout --kill-after=5s 60s git -C "$checkout" fetch -q --depth=1 origin "$revision"
    git -C "$checkout" checkout -q --detach "$revision"
    mv -- "$checkout" "${directory%/*}/"
    rmdir "$staging"
    staging=
  fi
  # An empty folder would otherwise resolve HEAD from the parent fork.
  if [[ ! -e "$directory/.git" || "$(git -C "$directory" rev-parse --verify -q HEAD)" != "$revision" ]]; then
    echo "Unexpected test dependency revision: $directory (expected $revision)" >&2
    exit 1
  fi
}

install_dependency nvim-lua/plenary.nvim 74b06c6c75e4eeb3108ec01852001636d85a932b
install_dependency nvim-tree/nvim-web-devicons ec309a0eaff6ea967e58c275996155ab5c16938d
