#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
export BUFFERLINE_TEST_PATH="${1-tests/}"
# Plenary exits successfully if find discovers no specs. Catch mistyped
# file names and empty directories before starting the editor.
if [[ $# -gt 1 || -z "$BUFFERLINE_TEST_PATH" || "$BUFFERLINE_TEST_PATH" == -* ]]; then
  echo "Usage: bash scripts/test.sh [spec file or directory]" >&2
  exit 2
fi
if ! specs=$(find "$BUFFERLINE_TEST_PATH" -type f -name '*_spec.lua' -print) || [[ -z "$specs" ]]; then
  echo "No test specs found at $BUFFERLINE_TEST_PATH" >&2
  exit 1
fi
mkdir -p .tests
export NVIM_LOG_FILE="$PWD/.tests/nvim.log"
# Plenary starts a child Neovim per spec. Its per-file deadline is in
# milliseconds, while the outer timeout in seconds bounds the whole suite.
timeout --kill-after=5s 120s "${NVIM_BIN:-nvim}" --headless --noplugin -i NONE \
  -u tests/minimal_init.lua -c 'runtime plugin/plenary.vim' \
  -c "lua require('plenary.test_harness').test_directory(vim.env.BUFFERLINE_TEST_PATH, {minimal_init = 'tests/minimal_init.lua', sequential = true, timeout = 10000})"
