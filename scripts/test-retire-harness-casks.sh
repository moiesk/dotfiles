#!/usr/bin/env bash
# Order and failure cases of scripts/retire-harness-casks.sh, with stand-ins for
# brew, nix, sudo and the installer. Intent: replace the Homebrew copies of
# Claude Code, Codex, Grok and Antigravity CLI with official ones, and keep
# their settings, which a zap would delete.
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
RETIRE="$DOTFILES_DIR/scripts/retire-harness-casks.sh"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT

mkdir -p "$TEST_DIR/prefix/bin"
cat >"$TEST_DIR/prefix/bin/brew" <<'EOF'
#!/usr/bin/env bash
printf 'brew %s\n' "$*" >>"${ORDER_LOG:?}"
if [[ "$1" == "list" && "$2" == "--cask" ]]; then
  printf '%s\n' "${BREW_LIST:-}"
  exit 0
fi
if [[ "$*" == *"--zap"* ]]; then
  printf 'zap was passed\n' >&2
  exit 99
fi
exit 0
EOF

cat >"$TEST_DIR/nix" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == *"homebrew.prefix"* ]]; then
  printf '%s' "${BREW_PREFIX:?}"
  exit 0
fi
if [[ "$*" == *"homebrew.casks"* ]]; then
  printf '%s\n' "${NIX_CASKS:-}"
  exit 0
fi
if [[ "$*" == *"home-manager.users"* ]]; then
  printf '%s\n' "${NIX_USERS:-}"
  exit 0
fi
printf 'unexpected nix: %s\n' "$*" >&2
exit 1
EOF

cat >"$TEST_DIR/id" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == "-un" ]]; then
  printf 'admin\n'
  exit 0
fi
if [[ "$1" == "-u" && "$2" == "admin" ]]; then
  printf '501\n'
  exit 0
fi
if [[ "$1" == "-u" && "$2" == "agent" ]]; then
  printf '502\n'
  exit 0
fi
printf 'unexpected id: %s\n' "$*" >&2
exit 1
EOF

cat >"$TEST_DIR/sudo" <<'EOF'
#!/usr/bin/env bash
printf 'sudo %s\n' "$*" >>"${ORDER_LOG:?}"
if [[ "$1" == "launchctl" && "$2" == "asuser" && "$4" == "sudo" && "$5" == "-u" ]]; then
  # Like the real sudo, do not pass the caller's variables on.
  shift 7
  exec env -u DOTFILES_HOST "$@"
fi
printf 'unexpected sudo: %s\n' "$*" >&2
exit 1
EOF

cat >"$TEST_DIR/install-agent-clis.sh" <<'EOF'
#!/usr/bin/env bash
printf 'install on %s\n' "${DOTFILES_HOST:-no host}" >>"${ORDER_LOG:?}"
exit "${INSTALL_STATUS:-0}"
EOF

chmod +x "$TEST_DIR/prefix/bin/brew" "$TEST_DIR/nix" "$TEST_DIR/id" "$TEST_DIR/sudo" "$TEST_DIR/install-agent-clis.sh"

fail() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

run_retire() {
  PATH="$TEST_DIR:$PATH" \
    DOTFILES_HOST=mini \
    BREW_PREFIX="$TEST_DIR/prefix" \
    DOTFILES_INSTALL_AGENT_CLIS="$TEST_DIR/install-agent-clis.sh" \
    ORDER_LOG="$TEST_DIR/order.log" \
    "$RETIRE"
}

reset_logs() {
  : >"$TEST_DIR/order.log"
}

# Nothing installed: no install, no uninstall.
reset_logs
export BREW_LIST="" NIX_CASKS=$'ghostty\nrex-app' NIX_USERS="admin agent" INSTALL_STATUS=0
if ! run_retire; then
  fail "empty cask list should succeed"
fi
if grep -q '^install on ' "$TEST_DIR/order.log" \
  || grep -q '^sudo ' "$TEST_DIR/order.log" \
  || grep -q 'uninstall' "$TEST_DIR/order.log"; then
  fail "empty cask list ran an install or uninstall"
fi

# Installed but still declared: do nothing.
reset_logs
export BREW_LIST=$'claude-code\ncodex\ngrok-build\nantigravity-cli' NIX_CASKS=$'claude-code\ncodex\ngrok-build\nantigravity-cli\nghostty'
if ! run_retire; then
  fail "declared casks should be left installed"
fi
if grep -q '^install on ' "$TEST_DIR/order.log" \
  || grep -q '^sudo ' "$TEST_DIR/order.log" \
  || grep -q 'uninstall' "$TEST_DIR/order.log"; then
  fail "declared casks were installed or uninstalled"
fi

# Installed and undeclared: every account, then uninstall, never --zap.
reset_logs
export BREW_LIST=$'claude-code\ncodex\ngrok-build\nantigravity-cli\nghostty' NIX_CASKS=$'ghostty\nrex-app' INSTALL_STATUS=0
if ! run_retire; then
  fail "retire of undeclared casks should succeed"
fi
expected=$'brew list --cask\ninstall on mini\nsudo launchctl asuser 502 sudo -u agent -H /usr/bin/env DOTFILES_HOST=mini '"$TEST_DIR/install-agent-clis.sh"$'\ninstall on mini\nbrew uninstall --cask claude-code\nbrew uninstall --cask codex\nbrew uninstall --cask grok-build\nbrew uninstall --cask antigravity-cli'
actual="$(cat "$TEST_DIR/order.log")"
[[ "$actual" == "$expected" ]] || fail "order was: $actual"
if grep -q -- '--zap' "$TEST_DIR/order.log"; then
  fail "uninstall passed --zap"
fi

# Install failure stops before any uninstall.
reset_logs
export INSTALL_STATUS=1
set +e
run_retire
status=$?
set -e
[[ "$status" -ne 0 ]] || fail "a failed install should stop the retire step"
if grep -q 'uninstall' "$TEST_DIR/order.log"; then
  fail "uninstall ran after a failed install"
fi
[[ "$(grep -c '^install on ' "$TEST_DIR/order.log")" -eq 1 ]] || fail "a failed install should not continue to the next account"

# Only the undeclared installed cask is removed.
reset_logs
export BREW_LIST=$'claude-code\ncodex' NIX_CASKS=$'codex\nghostty' INSTALL_STATUS=0
if ! run_retire; then
  fail "partial retire should succeed"
fi
uninstalls="$(grep '^brew uninstall --cask ' "$TEST_DIR/order.log" || true)"
[[ "$uninstalls" == "brew uninstall --cask claude-code" ]] || fail "partial uninstall list was: $uninstalls"

printf '%s\n' "retire stand-in checks passed"
