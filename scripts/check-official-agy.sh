#!/usr/bin/env bash
# Succeed when the given file is an Antigravity CLI binary signed by Google.
# Google's installer copies the binary to ~/.local/bin/agy, so there is no link
# into a vendor folder to tell the official copy from a hand-made one.
set -euo pipefail

# EQHXZ8M8AV is Google LLC's Apple Developer team.
[[ -f "$1" ]] && /usr/bin/codesign --verify --strict \
  -R='anchor apple generic and certificate leaf[subject.OU] = "EQHXZ8M8AV"' \
  "$1" 2>/dev/null
