#!/usr/bin/env bash
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "$TEST_ROOT"' EXIT

assert_json_value() {
  local file="$1" filter="$2" expected="$3" actual
  actual="$(jq -r "$filter" "$file")"
  if [[ "$actual" != "$expected" ]]; then
    printf 'expected %s in %s, got %s\n' "$expected" "$file" "$actual" >&2
    exit 1
  fi
}

# A fresh home has no harness-created files. Claude and agy get portable
# defaults; Codex and Pi remain absent until they need local configuration.
HOME="$TEST_ROOT/fresh-home" \
  "$DOTFILES_DIR/scripts/materialize-agent-configs.sh" "$DOTFILES_DIR" "$(command -v jq)"
assert_json_value "$TEST_ROOT/fresh-home/.claude/settings.json" '.theme' 'auto'
[[ ! -e "$TEST_ROOT/fresh-home/.codex/config.toml" ]]
[[ ! -e "$TEST_ROOT/fresh-home/.pi/agent/settings.json" ]]
[[ ! -e "$TEST_ROOT/fresh-home/.pi/agent/models.json" ]]

# Existing machine-local selections survive while portable keys are restored.
mkdir -p "$TEST_ROOT/existing-home/.claude"
printf '%s\n' '{"theme":"dark","model":"local-model","effortLevel":"high"}' \
  > "$TEST_ROOT/existing-home/.claude/settings.json"
HOME="$TEST_ROOT/existing-home" \
  "$DOTFILES_DIR/scripts/materialize-agent-configs.sh" "$DOTFILES_DIR" "$(command -v jq)"
assert_json_value "$TEST_ROOT/existing-home/.claude/settings.json" '.theme' 'auto'
assert_json_value "$TEST_ROOT/existing-home/.claude/settings.json" '.model' 'local-model'
assert_json_value "$TEST_ROOT/existing-home/.claude/settings.json" '.effortLevel' 'high'

# Legacy managed symlinks become independent mutable files.
mkdir -p "$TEST_ROOT/linked-home/.claude" "$TEST_ROOT/legacy"
printf '%s\n' '{"model":"linked-model"}' > "$TEST_ROOT/legacy/settings.json"
ln -s "$TEST_ROOT/legacy/settings.json" "$TEST_ROOT/linked-home/.claude/settings.json"
HOME="$TEST_ROOT/linked-home" \
  "$DOTFILES_DIR/scripts/materialize-agent-configs.sh" "$DOTFILES_DIR" "$(command -v jq)"
[[ ! -L "$TEST_ROOT/linked-home/.claude/settings.json" ]]
assert_json_value "$TEST_ROOT/linked-home/.claude/settings.json" '.model' 'linked-model'
assert_json_value "$TEST_ROOT/linked-home/.claude/settings.json" '.theme' 'auto'

# agy needs absolute paths, so the tracked ~/ mise rules expand to that home.
expected_agy_rules() {
  jq -cn --arg home "$1" '[
    "read_file(/etc/profiles)",
    "read_file(/nix/store)",
    "read_file(/nix/var/nix/profiles/default)",
    "read_file(/opt/homebrew)",
    "read_file(/run/current-system/sw)",
    "read_file(\($home)/.config/mise)",
    "read_file(\($home)/.local/share/mise/installs)",
    "read_file(\($home)/.local/share/mise/shims)",
    "read_file(\($home)/.local/state/mise)"
  ] | sort'
}

# agy gets every required Nix, Homebrew, and mise sandbox rule on a fresh home.
assert_json_value "$TEST_ROOT/fresh-home/.gemini/antigravity-cli/settings.json" \
  '.permissions.allow | sort | @json' "$(expected_agy_rules "$TEST_ROOT/fresh-home")"

# agy's runtime state and saved grants survive; tracked rules are appended once.
AGY_SETTINGS="$TEST_ROOT/agy-home/.gemini/antigravity-cli/settings.json"
mkdir -p "$(dirname "$AGY_SETTINGS")"
printf '%s\n' '{"trustedWorkspaces":["/work/repo"],"permissions":{"allow":["command(gh)","read_file(/nix/store)"],"deny":["command(sudo *)"]}}' \
  > "$AGY_SETTINGS"
for _ in 1 2; do
  HOME="$TEST_ROOT/agy-home" \
    "$DOTFILES_DIR/scripts/materialize-agent-configs.sh" "$DOTFILES_DIR" "$(command -v jq)"
done
assert_json_value "$AGY_SETTINGS" '.trustedWorkspaces[0]' '/work/repo'
assert_json_value "$AGY_SETTINGS" '.permissions.allow[0]' 'command(gh)'
assert_json_value "$AGY_SETTINGS" '.permissions.deny[0]' 'command(sudo *)'
assert_json_value "$AGY_SETTINGS" \
  '[.permissions.allow[] | select(. != "command(gh)")] | sort | @json' \
  "$(expected_agy_rules "$TEST_ROOT/agy-home")"

FIXTURE_DIR="$TEST_ROOT/other-kind-portable"
mkdir -p "$FIXTURE_DIR/home/.claude" "$FIXTURE_DIR/home/.gemini/antigravity-cli"
cp "$DOTFILES_DIR/home/.claude/settings.portable.json" \
  "$FIXTURE_DIR/home/.claude/settings.portable.json"
jq '.permissions.allow += ["command(~/bin/tool)"]' \
  "$DOTFILES_DIR/home/.gemini/antigravity-cli/settings.portable.json" \
  > "$FIXTURE_DIR/home/.gemini/antigravity-cli/settings.portable.json"
HOME="$TEST_ROOT/other-kind-home" \
  "$DOTFILES_DIR/scripts/materialize-agent-configs.sh" "$FIXTURE_DIR" "$(command -v jq)"
assert_json_value "$TEST_ROOT/other-kind-home/.gemini/antigravity-cli/settings.json" \
  '.permissions.allow | index("command(~/bin/tool)") != null' 'true'
assert_json_value "$TEST_ROOT/other-kind-home/.gemini/antigravity-cli/settings.json" \
  '.permissions.allow | sort | @json' \
  "$(jq -cn --argjson rules "$(expected_agy_rules "$TEST_ROOT/other-kind-home")" \
    '$rules + ["command(~/bin/tool)"] | sort')"

printf '%s\n' 'agent config materialization tests passed'
