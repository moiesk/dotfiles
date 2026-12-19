#!/usr/bin/env bash
# Fail before a switch when a headless host's auto-login account is missing.
# nix-darwin does not create accounts, and activation runs that account's
# Home Manager as the account, so a missing one aborts the switch after the
# system settings and Homebrew changes are already applied. Hosts without
# headless auto-login pass. Usage: check-headless-account.sh HOST
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
HOST="${1:?usage: check-headless-account.sh HOST}"

account="$(nix eval --raw "$DOTFILES_DIR#darwinConfigurations.$HOST.config" \
  --apply 'config: if (config.headless.enable or false) && config.headless.autoLoginUser != null then config.headless.autoLoginUser else ""')"
[[ -n "$account" ]] || exit 0

if ! id "$account" >/dev/null 2>&1; then
  printf 'error: host %s auto-logs in account %s, which does not exist; create it in System Settings > Users & Groups, then rerun\n' \
    "$HOST" "$account" >&2
  exit 1
fi

home="$(dscl . -read "/Users/$account" NFSHomeDirectory 2>/dev/null | awk '{ print $2 }')"
if [[ -z "$home" || ! -d "$home" ]]; then
  printf 'error: account %s has no home directory (%s); sign in as %s once, then rerun\n' \
    "$account" "${home:-<unset>}" "$account" >&2
  exit 1
fi
