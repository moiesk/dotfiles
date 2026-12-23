#!/usr/bin/env bash
# Succeed when the given path is Google's standalone Antigravity CLI. A link does
# not count: it can lead into the Homebrew cask, whose removal would break it.
set -euo pipefail

# Google signs every Antigravity CLI release as "cli". EQHXZ8M8AV is Google LLC's
# Apple Developer team, which also signs its other programs, such as Chrome.
[[ -f "$1" && ! -L "$1" && -x "$1" ]] && /usr/bin/codesign --verify --strict \
  -R='identifier "cli" and anchor apple generic and certificate leaf[subject.OU] = "EQHXZ8M8AV"' \
  "$1" 2>/dev/null
