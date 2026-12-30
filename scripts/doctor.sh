#!/usr/bin/env bash
# Verify the important outcomes without changing the machine.
set -uo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
FAILURES=0

pass() { printf '\033[1;32m✓\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31m✗\033[0m %s\n' "$*"; FAILURES=$((FAILURES + 1)); }

HOST="$("$DOTFILES_DIR/scripts/host.sh")" || HOST=""
if [[ -n "$HOST" ]]; then
  pass "Dotfiles host is $HOST"
else
  fail "Could not determine the dotfiles host"
fi

FLAKE="$DOTFILES_DIR"
# As in post-switch.sh: Nix refuses another account's Git checkout without path:.
[[ -O "$DOTFILES_DIR" ]] || FLAKE="path:$DOTFILES_DIR"
FIRSTMATE="$(nix eval --json "$FLAKE#darwinConfigurations.$HOST.config.dotfiles.firstmate.enable" 2>/dev/null || true)"
if [[ "$FIRSTMATE" != true && "$FIRSTMATE" != false ]]; then
  fail "Could not read dotfiles.firstmate.enable from the flake"
fi

command_names=(nix brew git gh codex claude grok pi omlx nvim starship fzf mise uv bun vips gh-axi chrome-devtools-axi lavish-axi no-mistakes)
agent_helpers=(gh-axi chrome-devtools-axi lavish-axi)
skill_names=(chrome-devtools-axi gh-axi lavish-axi)
if [[ "$FIRSTMATE" == true ]]; then
  command_names+=(quota-axi tasks-axi treehouse)
  agent_helpers+=(quota-axi tasks-axi)
  skill_names+=(quota-axi tasks-axi)
fi
# Laptop-only commands: agy from scripts/install-agent-clis.sh, the rest from
# the Homebrew list in hosts/mac.nix.
if [[ "$HOST" == "mac" ]]; then
  command_names+=(agy omp octomon herdr)
fi
for command_name in "${command_names[@]}"; do
  if command -v "$command_name" >/dev/null 2>&1; then
    pass "$command_name is available"
  else
    fail "$command_name is missing"
  fi
done

# Official per-account copies. Homebrew's bin must not still shadow them.
# /bin/realpath canonicalizes '..' and is on sudo's secure_path.
check_official_cli() {
  local name="$1" vendor="$2" resolved="" real="" vendor_root=""
  resolved="$(command -v "$name" 2>/dev/null || true)"
  if [[ "$resolved" != "$HOME/.local/bin/$name" ]]; then
    fail "$name resolves to ${resolved:-<missing>}, expected $HOME/.local/bin/$name"
    return
  fi
  real="$(/bin/realpath -q "$resolved" 2>/dev/null || true)"
  vendor_root="$(/bin/realpath -q "$vendor" 2>/dev/null || true)"
  if [[ -z "$real" || -z "$vendor_root" ]] || [[ "$real" != "$vendor_root" && "$real" != "$vendor_root"/* ]]; then
    fail "$name does not link into $vendor (resolved ${real:-<missing>})"
    return
  fi
  if "$resolved" --version >/dev/null 2>&1; then
    pass "$name is the official copy in ~/.local/bin"
  else
    fail "$name --version failed"
  fi
}

check_official_cli claude "$HOME/.local/share/claude"
check_official_cli codex "$HOME/.codex/packages/standalone"
check_official_cli grok "$HOME/.grok"

if [[ "$HOST" == "mac" ]]; then
  agy_path="$(command -v agy 2>/dev/null || true)"
  if [[ "$agy_path" != "$HOME/.local/bin/agy" ]]; then
    fail "agy resolves to ${agy_path:-<missing>}, expected $HOME/.local/bin/agy"
  elif "$DOTFILES_DIR/scripts/check-official-agy.sh" "$agy_path"; then
    pass "agy is the official copy in ~/.local/bin"
  else
    fail "agy in ~/.local/bin is not Google's standalone Antigravity CLI"
  fi
fi

for leftover in claude codex grok agent agy; do
  if [[ -e "/opt/homebrew/bin/$leftover" || -L "/opt/homebrew/bin/$leftover" ]]; then
    fail "$leftover is still in /opt/homebrew/bin"
  else
    pass "no $leftover in /opt/homebrew/bin"
  fi
done

# The ghostty cask links no command into Homebrew's bin, so PATH finds it only
# in shells whose PATH already has the app's folder; check the app's own copy.
if [[ -x /Applications/Ghostty.app/Contents/MacOS/ghostty ]]; then
  pass "ghostty is available"
else
  fail "ghostty is missing"
fi

for agent_helper in "${agent_helpers[@]}"; do
  if "$agent_helper" --help >/dev/null 2>&1; then
    pass "$agent_helper runs successfully"
  else
    fail "$agent_helper is installed but cannot run"
  fi
done

if [[ "$FIRSTMATE" == true ]]; then
  if [[ -d "$HOME/firstmate/.git" ]] &&
    git -C "$HOME/firstmate" remote get-url origin 2>/dev/null | rg -q '(^|[:/])kunchenguid/firstmate(?:\.git)?$'; then
    pass "Firstmate agent distro is installed"
  else
    fail "Firstmate agent distro is missing or has an unexpected origin"
  fi
fi

# Grok Bot keeps agent-writable settings outside this repository. Trip these
# switches if they turn on; this does not establish effective permissions.
grokbot_settings="$HOME/.grokbot/settings.json"
if [[ ! -e "$grokbot_settings" && ! -L "$grokbot_settings" ]]; then
  pass "Grok Bot settings file is absent"
elif jq -s -e 'length == 1 and (.[0] | type == "object"
    and .messagesSendEnabled != true
    and .messagesReadEnabled != true
    and .messagesEnabled != true
    and .macMailSendEnabled != true
    and .egressTunnelEnabled != true
    and .webauthnProxyEnabled != true
    and .localToolPermission != "always")' "$grokbot_settings" >/dev/null 2>&1; then
  pass "Grok Bot monitored settings switches remain off"
else
  fail "Grok Bot monitored settings switch is on, or $grokbot_settings is malformed or unreadable"
fi

# mac-mail-tools-gate.json is deliberately not checked: Grok Bot mirrors the
# server-side sand_mac_mail_drafts feature flag into it, so it reports rollout to
# the account, not a user switch. Mail sending is covered by macMailSendEnabled.
for grokbot_gate in local-computer-use-gate.json local-computer-use-overlay-gate.json; do
  grokbot_gate_path="$HOME/.grokbot/$grokbot_gate"
  if [[ ! -e "$grokbot_gate_path" && ! -L "$grokbot_gate_path" ]]; then
    pass "Grok Bot $grokbot_gate is absent"
  elif jq -s -e 'length == 1 and (.[0] | type == "object" and .isOn != true)' "$grokbot_gate_path" >/dev/null 2>&1; then
    pass "Grok Bot $grokbot_gate switch remains off"
  else
    fail "Grok Bot $grokbot_gate switch is on, or file is malformed or unreadable"
  fi
done

for skill_name in "${skill_names[@]}"; do
  skill_path="$HOME/.agents/skills/$skill_name/SKILL.md"
  if [[ -r "$skill_path" ]]; then
    pass "$skill_name skill is available"
  else
    fail "$skill_name skill is missing"
  fi
done

if [[ "$(mise exec -- node --version 2>/dev/null)" == "v24.24.0" ]]; then
  pass "mise provides Node 24.24.0"
else
  fail "mise does not provide Node 24.24.0"
fi

if mise exec -- ruby --version 2>/dev/null | rg -q '^ruby 4\.1\.0'; then
  pass "mise provides Ruby 4.1.0"
else
  fail "mise does not provide Ruby 4.1.0"
fi

if [[ -r /opt/homebrew/share/zsh/site-functions/_brew ]]; then
  pass "Homebrew zsh completion is readable"
else
  fail "Homebrew zsh completion is missing or points to a missing target"
fi

homebrew_check=""
if homebrew_check="$("$DOTFILES_DIR"/scripts/check-homebrew-current.sh)"; then
  pass "Homebrew packages are current"
else
  fail "$homebrew_check"
fi

# Pi is a deliberately rolling first-party harness (decisions #34/#36): it is
# unpinned and installed at the latest release each rebuild, like the greedy
# casks, so the doctor does not compare its version with a pin.
pi_installed_version="$(pi --version 2>/dev/null || true)"
if [[ -n "$pi_installed_version" ]]; then
  pass "Pi is installed and rolling to latest ($pi_installed_version)"
else
  fail "Pi is not installed or cannot report a version"
fi

# post-switch.sh only warns when it cannot switch Pi, so this is where the
# rebuild fails.
if cmp -s "$DOTFILES_DIR/scripts/pi-installed-libraries.mjs" \
  "$HOME/.local/share/agent-tools/node_modules/.bin/pi"; then
  pass "Pi loads its installed libraries"
else
  fail "Pi is not switched to its installed libraries; see the warning from post-switch.sh"
fi

if [[ -f "$HOME/.claude/settings.json" ]] &&
  [[ ! -L "$HOME/.claude/settings.json" ]] &&
  jq -s -e '.[0] * .[1] == .[0]' \
    "$HOME/.claude/settings.json" \
    "$DOTFILES_DIR/home/.claude/settings.portable.json" >/dev/null 2>&1; then
  pass "Claude settings are mutable and include portable defaults"
else
  fail "Claude settings are missing, linked, invalid, or lack portable defaults"
fi

if [[ -r /etc/codex/config.toml ]] &&
  cmp -s /etc/codex/config.toml "$DOTFILES_DIR/home/.codex/config.defaults.toml"; then
  pass "Codex system defaults are installed"
else
  fail "Codex system defaults are missing or stale"
fi

for mutable_config in \
  "$HOME/.codex/config.toml" \
  "$HOME/.pi/agent/settings.json" \
  "$HOME/.pi/agent/models.json"; do
  if [[ ! -e "$mutable_config" ]]; then
    pass "$mutable_config is absent and may be created by its harness"
  elif [[ -L "$mutable_config" ]]; then
    fail "$mutable_config is still linked into the dotfiles repository"
  elif [[ "$mutable_config" == *.json ]] && ! jq empty "$mutable_config" >/dev/null 2>&1; then
    fail "$mutable_config is not valid JSON"
  else
    pass "$mutable_config is machine-local"
  fi
done

check_default() {
  local label="$1" expected="$2"
  shift 2
  local actual
  actual="$(defaults read "$@" 2>/dev/null || true)"
  if [[ "$actual" == "$expected" ]]; then
    pass "$label = $expected"
  else
    fail "$label expected $expected, got ${actual:-<unset>}"
  fi
}

check_default "Dock autohide" "1" com.apple.dock autohide
check_default "Automatic appearance" "1" -g AppleInterfaceStyleSwitchesAutomatically
check_default "Finder tab bar" "1" com.apple.finder ShowTabView
check_default "Finder prefers tabs" "always" com.apple.finder AppleWindowTabbingMode

# Always-on agent server checks (modules/headless.nix and hosts/mini.nix).
if [[ "$HOST" == "mini" ]]; then
  pmset_sleep="$(pmset -g 2>/dev/null | awk '$1 == "sleep" { print $2; exit }')"
  if [[ "$pmset_sleep" == "0" ]]; then
    pass "pmset: system sleep is off (sleep 0)"
  else
    fail "pmset: system sleep expected 0, got ${pmset_sleep:-<unset>}"
  fi

  for pmset_setting in autorestart womp powernap; do
    case "$pmset_setting" in
      powernap) pmset_expected=0 ;;
      *) pmset_expected=1 ;;
    esac
    pmset_actual="$(pmset -g 2>/dev/null | awk -v key="$pmset_setting" '$1 == key { print $2; exit }')"
    if [[ "$pmset_actual" == "$pmset_expected" ]]; then
      pass "pmset: $pmset_setting = $pmset_expected"
    else
      fail "pmset: $pmset_setting expected $pmset_expected, got ${pmset_actual:-<unset>}"
    fi
  done

  # The admin's Rex server (hosts/mini.nix), the way in away from home.
  rex_admin_state="$(launchctl print system/org.nixos.rex-admin 2>/dev/null \
    | awk '$1 == "state" && !seen { sub(/^[^=]*= /, ""); print; seen = 1 }' || true)"
  if [[ "$rex_admin_state" == "running" ]]; then
    pass "Admin Rex server is running"
  else
    fail "Admin Rex server is not running (state: ${rex_admin_state:-not loaded})"
  fi

  # Ask the local sshd which sign-in methods it offers. BatchMode never types
  # a password; the server still lists its methods in "Permission denied (...)".
  ssh_methods="$(ssh -o BatchMode=yes -o ConnectTimeout=5 \
    -o PubkeyAuthentication=no -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
    -o PreferredAuthentications=password,keyboard-interactive \
    localhost true 2>&1 | sed -nE 's/.*Permission denied \(([^)]*)\).*/\1/p')"
  if [[ -z "$ssh_methods" ]]; then
    fail "sshd did not answer on localhost (is Remote Login on?)"
  elif [[ "$ssh_methods" == *password* || "$ssh_methods" == *keyboard-interactive* ]]; then
    fail "sshd still offers password sign-in ($ssh_methods)"
  else
    pass "sshd rejects passwords (offers: $ssh_methods)"
  fi

  # sshd -G prints the effective config without root.
  admin_user="$(nix eval --raw "$FLAKE#darwinConfigurations.$HOST.config.system.primaryUser" 2>/dev/null || true)"
  sshd_effective="$(/usr/sbin/sshd -G 2>/dev/null || true)"
  ssh_allow_users="$(awk 'tolower($1) == "allowusers" { for (i = 2; i <= NF; i++) print $i }' <<<"$sshd_effective" | sort -u | paste -sd ' ' -)"
  if [[ -z "$sshd_effective" ]]; then
    fail "Could not read sshd's effective config (sshd -G)"
  elif [[ -z "$admin_user" ]]; then
    fail "Could not read system.primaryUser from the flake"
  else
    if [[ "$ssh_allow_users" == "$admin_user" ]]; then
      pass "sshd lets only $admin_user sign in"
    else
      fail "sshd AllowUsers expected $admin_user, got ${ssh_allow_users:-<unset, so every account>}"
    fi
  fi

  agent_user="$(nix eval --raw "$FLAKE#darwinConfigurations.$HOST.config.headless.autoLoginUser" 2>/dev/null || true)"
  if [[ -z "$agent_user" ]]; then
    fail "Could not read headless.autoLoginUser from the flake"
  else
    if ! id "$agent_user" >/dev/null 2>&1; then
      fail "Account $agent_user does not exist"
    elif dseditgroup -o checkmember -m "$agent_user" admin >/dev/null 2>&1; then
      fail "$agent_user is an admin, so it can use sudo"
    else
      pass "$agent_user is not an admin"
    fi
    # sudo -n never prompts; for the agent account it must fail.
    if [[ "$(id -un)" == "$agent_user" ]]; then
      if sudo -n true >/dev/null 2>&1; then
        fail "sudo -n works for $agent_user"
      else
        pass "sudo -n fails for $agent_user"
      fi
    fi

    login_user="$(defaults read /Library/Preferences/com.apple.loginwindow autoLoginUser 2>/dev/null || true)"
    if [[ "$login_user" == "$agent_user" && -e /etc/kcpassword ]]; then
      pass "Auto-login is set for $agent_user"
    else
      fail "Auto-login is not set for $agent_user (got ${login_user:-<unset>}; pick it under Users & Groups > Automatically log in as)"
    fi

    # The admin applies this checkout as root, so the agent must not be able
    # to change anything in it, at any depth: every entry belongs to the
    # checkout's owner (or root), and none but symlinks is group- or
    # world-writable.
    dotfiles_owner="$(stat -f %Su "$DOTFILES_DIR" 2>/dev/null || true)"
    if [[ -z "$dotfiles_owner" ]]; then
      fail "Could not read the owner of $DOTFILES_DIR"
    elif [[ "$dotfiles_owner" == "$agent_user" ]]; then
      fail "$DOTFILES_DIR is owned by $agent_user"
    else
      loose_entry="$(find "$DOTFILES_DIR" \( \( ! -user "$dotfiles_owner" ! -user root \) \
        -o \( ! -type l \( -perm -g+w -o -perm -o+w \) \) \) -print -quit 2>/dev/null || true)"
      if [[ -z "$loose_entry" ]]; then
        loose_entry="$(find "$DOTFILES_DIR" -print0 | while IFS= read -r -d '' entry; do
          # macOS ls -e exposes ACL entries; find does not print their rights.
          # shellcheck disable=SC2012
          if ls -lde "$entry" 2>/dev/null | awk '
            /^[[:space:]]*[0-9]+:.* allow / {
              rights = substr($0, index($0, " allow ") + 7)
              count = split(rights, parts, /[,[:space:]]+/)
              for (i = 1; i <= count; i++)
                if (parts[i] ~ /^(write|append|add_file|add_subdirectory|delete|delete_child|writeattr|writeextattr|writesecurity|chown)$/)
                  found = 1
            }
            END { exit !found }
          '; then
            printf '%s\n' "$entry"
            break
          fi
        done)"
      fi
      if [[ -n "$loose_entry" ]]; then
        fail "$DOTFILES_DIR has an entry $agent_user may change (ownership, mode, or ACL): $loose_entry"
      else
        pass "$DOTFILES_DIR is not writable by $agent_user"
      fi
    fi
  fi

  if [[ "$(fdesetup isactive 2>/dev/null || true)" == "false" ]]; then
    pass "FileVault is off, so auto-login can work"
  else
    fail "FileVault is on or unknown, so auto-login cannot work"
  fi
fi

if [[ "$FAILURES" -gt 0 ]]; then
  printf '\n%d check(s) failed.\n' "$FAILURES" >&2
  exit 1
fi

printf '\nAll checks passed.\n'
