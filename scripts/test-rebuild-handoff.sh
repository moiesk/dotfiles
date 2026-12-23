#!/usr/bin/env bash
# Run rebuild.sh from a disposable checkout up to activation, with stand-ins for
# Nix, Homebrew, darwin-rebuild and the vendor downloads. Intent: a rebuild
# replaces Homebrew's Antigravity CLI with Google's and keeps its settings,
# whichever brew the shell finds first.
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
TEST_DIR="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$TEST_DIR"' EXIT
CHECKOUT="$TEST_DIR/checkout"
STUBS="$TEST_DIR/stubs"
SETTINGS='{"trustedWorkspaces":["/work/repo"]}'
# The stand-in switch exits with this, so a run that got there is told apart
# from one that stopped earlier.
ACTIVATED=42

mkdir -p "$CHECKOUT/home/.claude" "$STUBS" "$TEST_DIR/shadow"
cp "$DOTFILES_DIR/rebuild.sh" "$CHECKOUT/"
cp -R "$DOTFILES_DIR/scripts" "$CHECKOUT/scripts"
cp "$DOTFILES_DIR/home/.claude/settings.portable.json" "$CHECKOUT/home/.claude/"
ln -s "$(command -v jq)" "$STUBS/jq"

# Only Google can sign the real binary, so the signature is left out here.
cat >"$CHECKOUT/scripts/check-official-agy.sh" <<'EOF'
#!/usr/bin/env bash
[[ -f "$1" && ! -L "$1" && -x "$1" ]]
EOF

cat >"$STUBS/nix" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  *"--json"*"homebrew.casks"*) printf '["ghostty"]' ;;
  *"--json"*) printf '[]' ;;
  *"homebrew.prefix"*) printf '%s' "${TEST_HOME:?}/prefix" ;;
  *"homebrew.casks"*) printf 'ghostty' ;;
  *"home-manager.users"*) id -un ;;
  *"dotfilesDir"*) printf '%s' "${TEST_CHECKOUT:?}" ;;
  *"headless"*) ;;
  *) printf 'unexpected nix: %s\n' "$*" >&2; exit 1 ;;
esac
EOF

cat >"$STUBS/git" <<'EOF'
#!/usr/bin/env bash
printf '%040d\tHEAD\n' 0
EOF

cat >"$STUBS/sudo" <<'EOF'
#!/usr/bin/env bash
exec "$@"
EOF

# Activation's zap: an undeclared cask still installed loses its settings.
cat >"$STUBS/darwin-rebuild" <<EOF
#!/usr/bin/env bash
printf 'darwin-rebuild %s\n' "\$1" >>"\$TEST_HOME/log"
[[ "\$1" == switch ]] || exit 0
if [[ -e "\$TEST_HOME/prefix/Caskroom/antigravity-cli" ]]; then
  rm -rf "\$HOME/.gemini/antigravity-cli"
fi
exit $ACTIVATED
EOF

# Each vendor's layout: three link into a vendor folder, Antigravity's is a file.
# Like Google's installer, each asks for a profile edit when its bin is not on PATH.
cat >"$STUBS/curl" <<'EOF'
#!/usr/bin/env bash
url="${@: -1}"
while [[ "$1" != "-o" ]]; do shift; done
out="$2"
if [[ -n "${REFUSED_URL:-}" && "$url" == "$REFUSED_URL" ]]; then
  printf 'refused %s\n' "$url" >>"$TEST_HOME/log"
  exit 7
fi
case "$url" in
  https://claude.ai/*) name=claude vendor=.local/share/claude ;;
  https://chatgpt.com/*) name=codex vendor=.codex/packages/standalone ;;
  https://x.ai/*) name=grok vendor=.grok ;;
  https://antigravity.google/cli/install.sh) name=agy vendor=.local/bin ;;
  *) exit 6 ;;
esac
cat >"$out" <<INSTALLER
case ":\$PATH:" in
  *":\$HOME/.local/bin:"*) ;;
  *) echo "add \$HOME/.local/bin to your shell profile" ;;
esac
mkdir -p "\$HOME/$vendor" "\$HOME/.local/bin"
printf '#!/bin/sh\necho official $name\n' >"\$HOME/$vendor/$name"
chmod +x "\$HOME/$vendor/$name"
[ "$name" = agy ] || ln -sf "\$HOME/$vendor/$name" "\$HOME/.local/bin/$name"
INSTALLER
EOF

cat >"$TEST_DIR/brew" <<'EOF'
#!/usr/bin/env bash
caskroom="$TEST_HOME/prefix/Caskroom"
case "$*" in
  "list --cask") ls "$caskroom" ;;
  "uninstall --cask "*)
    printf 'brew %s\n' "$*" >>"$TEST_HOME/log"
    rm -r "${caskroom:?}/$3"
    ;;
  "bundle dump"*) ls "$caskroom" | sed 's/.*/cask "&"/' >"${4#--file=}" ;;
  leaves) ;;
  *) printf 'unexpected brew: %s\n' "$*" >&2; exit 1 ;;
esac
EOF
# Another Homebrew, first on PATH, that has nothing installed.
cat >"$TEST_DIR/shadow/brew" <<EOF
#!/usr/bin/env bash
[[ "\$*" != "--prefix" ]] || printf '%s\n' "$TEST_DIR/shadow"
EOF
chmod +x "$STUBS"/* "$TEST_DIR/brew" "$TEST_DIR/shadow/brew"

fail() {
  printf 'error: %s\n' "$*" >&2
  [[ ! -s "$TEST_HOME/output" ]] || cat "$TEST_HOME/output" >&2
  exit 1
}

# A home whose agy is a link into the cask, and the Homebrew that holds the cask.
new_home() {
  TEST_HOME="$(mktemp -d "$TEST_DIR/home.XXXXXX")"
  AGY="$TEST_HOME/home/.local/bin/agy"
  LIVE_SETTINGS="$TEST_HOME/home/.gemini/antigravity-cli/settings.json"
  local payload="$TEST_HOME/prefix/Caskroom/antigravity-cli/1.6.3"
  mkdir -p "$payload" "$TEST_HOME/prefix/bin" "$TEST_HOME/prefix/Caskroom/ghostty" \
    "$(dirname "$AGY")" "$(dirname "$LIVE_SETTINGS")"
  cp "$TEST_DIR/brew" "$TEST_HOME/prefix/bin/brew"
  printf '#!/bin/sh\necho cask agy\n' >"$payload/antigravity"
  chmod +x "$payload/antigravity"
  ln -s "$payload/antigravity" "$AGY"
  printf '%s' "$SETTINGS" >"$LIVE_SETTINGS"
  : >"$TEST_HOME/log"
}

# rebuild PATH_PREFIX [ARGUMENT...]: sets STATUS.
rebuild() {
  local path_prefix="$1"
  shift
  set +e
  env -i HOME="$TEST_HOME/home" USER="$(id -un)" TMPDIR="$TEST_DIR" \
    PATH="$path_prefix$STUBS:/usr/bin:/bin:/usr/sbin:/sbin" \
    DOTFILES_HOST=mac REFUSED_URL="${REFUSED_URL:-}" \
    TEST_HOME="$TEST_HOME" TEST_CHECKOUT="$CHECKOUT" \
    "$CHECKOUT/rebuild.sh" "$@" >"$TEST_HOME/output" 2>&1 </dev/null
  STATUS=$?
  set -e
}

settings_kept() {
  [[ -f "$LIVE_SETTINGS" && "$(cat "$LIVE_SETTINGS")" == "$SETTINGS" ]]
}

for path_prefix in "" "$TEST_DIR/shadow:"; do
  case_name="${path_prefix:+another brew first on PATH}"
  case_name="${case_name:-no brew on PATH}"

  # --yes skips the preview, never the retirement before cleanup.
  new_home
  rebuild "$path_prefix" --yes
  [[ "$STATUS" -eq "$ACTIVATED" ]] || fail "$case_name: rebuild --yes stopped before activation ($STATUS)"
  expected=$'brew uninstall --cask antigravity-cli\ndarwin-rebuild build\ndarwin-rebuild switch'
  [[ "$(cat "$TEST_HOME/log")" == "$expected" ]] || fail "$case_name: order was: $(cat "$TEST_HOME/log")"
  settings_kept || fail "$case_name: Antigravity settings were lost"
  [[ ! -L "$AGY" && "$("$AGY")" == "official agy" ]] || fail "$case_name: agy is not the standalone official copy"
  ! grep -q 'to your shell profile' "$TEST_HOME/output" || fail "$case_name: an installer asked for a shell profile edit"

  # Without --yes, the preview reports what activation would remove.
  new_home
  mkdir "$TEST_HOME/prefix/Caskroom/undeclared-app"
  rebuild "$path_prefix"
  [[ "$STATUS" -ne 0 && "$STATUS" -ne "$ACTIVATED" ]] || fail "$case_name: the preview let an undeclared cask through"
  grep -qx '  - undeclared-app' "$TEST_HOME/output" || fail "$case_name: the preview did not list the undeclared cask"
done

# Only Antigravity's download fails: nothing is removed and nothing activates.
new_home
REFUSED_URL=https://antigravity.google/cli/install.sh
rebuild "" --yes
REFUSED_URL=""
[[ "$STATUS" -ne 0 && "$STATUS" -ne "$ACTIVATED" ]] || fail "a refused Antigravity download did not stop the rebuild"
[[ "$(cat "$TEST_HOME/log")" == "refused https://antigravity.google/cli/install.sh" ]] ||
  fail "after a refused Antigravity download: $(cat "$TEST_HOME/log")"
settings_kept || fail "a refused Antigravity download lost the settings"
[[ "$("$AGY")" == "cask agy" ]] || fail "a refused Antigravity download broke the working agy"

# Casks without their brew cannot be checked, so cleanup must not be reached.
new_home
rm "$TEST_HOME/prefix/bin/brew"
rebuild "" --yes
[[ "$STATUS" -ne 0 && "$STATUS" -ne "$ACTIVATED" ]] || fail "casks without a brew did not stop the rebuild"
settings_kept || fail "casks without a brew lost the settings"

printf '%s\n' "rebuild handoff checks passed"
