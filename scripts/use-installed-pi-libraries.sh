#!/usr/bin/env bash
# Make the `pi` command in an npm prefix load Pi's libraries from that prefix's
# node_modules, where the agent-tools overrides apply.
set -euo pipefail

scripts_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
prefix="${1:?usage: use-installed-pi-libraries.sh <npm prefix holding Pi>}"
package="$prefix/node_modules/@earendil-works/pi-coding-agent"
version="$(jq -er '.version' "$package/package.json")"
# Each release declares its own start file; the path inside it is not stable.
start="$package/$(jq -er '.bin.pi' "$package/package.json")"

shipped="$(mktemp)"
trap 'rm -f "$shipped"' EXIT
cp "$start" "$shipped"
cp "$scripts_dir/pi-installed-libraries.mjs" "$start"

if ! started="$(PI_OFFLINE=1 "$prefix/node_modules/.bin/pi" --version)" ||
  [[ "$started" != "$version" ]]; then
  cp "$shipped" "$start"
  printf 'error: Pi %s does not start from its installed packages; its own start file is back, so pi runs the libraries bundled inside it\n' \
    "$version" >&2
  exit 1
fi
