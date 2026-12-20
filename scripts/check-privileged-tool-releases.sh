#!/usr/bin/env bash
# Report stable privileged-tool releases after the routine cooldown.
# Tier B (treehouse, no-mistakes) is pinned in flake.lock; Tier A (gh-axi,
# chrome-devtools-axi, quota-axi) is pinned in agent-tools/package.json or
# firstmate-tools/package.json. Both
# tiers get the same hold: a release past cooldown fails until the pin moves.
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
GH_AXI_BIN="${GH_AXI_BIN:-gh-axi}"
NPM_BIN="${NPM_BIN:-npm}"
COOLDOWN_DAYS="${TOOL_UPDATE_COOLDOWN_DAYS:-7}"
NOW_EPOCH="${TOOL_UPDATE_NOW_EPOCH:-$(date -u +%s)}"
EXCEPTIONS_FILE="${FIRSTMATE_FLOOR_EXCEPTIONS_FILE:-$DOTFILES_DIR/security/firstmate-floor-exceptions.json}"
BLOCKED_RELEASES_FILE="${BLOCKED_TOOL_RELEASES_FILE:-$DOTFILES_DIR/security/blocked-tool-releases.json}"
FAILURES=0

"$DOTFILES_DIR/scripts/check-firstmate-floor-exceptions.sh"

# A curated release is deliberately not adopted because it is broken upstream
# (e.g. a released flake that no longer builds). While it stays latest, the
# cooldown hold on the older reviewed pin is the intended state, not a failure.
is_blocked_release() {
  local dependency="$1" version="$2"
  [[ -f "$BLOCKED_RELEASES_FILE" ]] || return 1
  jq -e --arg dependency "$dependency" --arg version "$version" '
    any(.blocked[];
      .dependency == $dependency and .blocked_version == $version)
  ' "$BLOCKED_RELEASES_FILE" >/dev/null
}

has_floor_exception() {
  local dependency="$1" pinned="$2"
  jq -e --arg dependency "$dependency" --arg pinned "$pinned" '
    any(.exceptions[];
      .dependency == $dependency and .adopted_version == $pinned)
  ' "$EXCEPTIONS_FILE" >/dev/null
}

check_pinned_cooldown() {
  local dependency="$1" displayed_pin="$2" exception_version="$3" published="$4"
  local published_epoch age_seconds cooldown_seconds
  if ! published_epoch="$(node -e \
    'const value = Date.parse(process.argv[1]); if (!Number.isFinite(value)) process.exit(1); console.log(Math.floor(value / 1000));' \
    "$published")"; then
    printf 'error: %s pinned release %s has a malformed publication timestamp\n' \
      "$dependency" "$displayed_pin" >&2
    FAILURES=$((FAILURES + 1))
    return 1
  fi
  age_seconds=$((NOW_EPOCH - published_epoch))
  cooldown_seconds=$((COOLDOWN_DAYS * 86400))
  if ((age_seconds < cooldown_seconds)); then
    if has_floor_exception "$dependency" "$exception_version"; then
      printf '%s pinned release %s is inside cooldown under a valid Firstmate floor exception\n' \
        "$dependency" "$displayed_pin"
      return 0
    fi
    printf 'error: %s pinned release %s is still in the %s-day cooldown without a valid Firstmate floor exception\n' \
      "$dependency" "$displayed_pin" "$COOLDOWN_DAYS" >&2
    FAILURES=$((FAILURES + 1))
    return 1
  fi
  return 0
}

check_release() {
  local input_name="$1" repository="$2"
  local pinned metadata latest published published_epoch now age_seconds cooldown_seconds
  local pinned_metadata pinned_published

  if ! pinned="$(jq -er --arg input "$input_name" \
    '.nodes[$input].original.ref' "$DOTFILES_DIR/flake.lock")"; then
    printf 'error: could not read pinned release for %s from flake.lock\n' "$input_name" >&2
    FAILURES=$((FAILURES + 1))
    return
  fi

  if ! metadata="$("$GH_AXI_BIN" api GET "/repos/$repository/releases/latest")"; then
    printf 'error: could not fetch latest release metadata for %s with %s\n' \
      "$repository" "$GH_AXI_BIN" >&2
    FAILURES=$((FAILURES + 1))
    return
  fi
  latest="$(awk -F': ' '/^tag_name:/ { print $2; exit }' <<<"$metadata")"
  published="$(awk -F': ' '/^published_at:/ { print $2; exit }' <<<"$metadata")"
  published="${published%\"}"
  published="${published#\"}"

  if [[ -z "$latest" || -z "$published" ]]; then
    printf 'error: incomplete release metadata for %s\n' "$repository" >&2
    FAILURES=$((FAILURES + 1))
    return
  fi

  if [[ "$pinned" == "$latest" ]]; then
    pinned_published="$published"
  else
    if ! pinned_metadata="$($GH_AXI_BIN api GET "/repos/$repository/releases/tags/$pinned")"; then
      printf 'error: could not fetch pinned release metadata for %s with %s\n' \
        "$repository" "$GH_AXI_BIN" >&2
      FAILURES=$((FAILURES + 1))
      return
    fi
    pinned_published="$(awk -F': ' '/^published_at:/ { print $2; exit }' <<<"$pinned_metadata")"
    pinned_published="${pinned_published%\"}"
    pinned_published="${pinned_published#\"}"
  fi
  if [[ -z "$pinned_published" ]]; then
    printf 'error: incomplete pinned release metadata for %s %s\n' "$repository" "$pinned" >&2
    FAILURES=$((FAILURES + 1))
    return
  fi
  check_pinned_cooldown "$input_name" "$pinned" "${pinned#v}" "$pinned_published" || return

  if [[ "$pinned" == "$latest" ]]; then
    printf '%s is on the latest stable release (%s)\n' "$input_name" "$pinned"
    return
  fi

  published_epoch="$(node -e \
    'const value = Date.parse(process.argv[1]); if (!Number.isFinite(value)) process.exit(1); console.log(Math.floor(value / 1000));' \
    "$published")"
  now="$NOW_EPOCH"
  age_seconds=$((now - published_epoch))
  cooldown_seconds=$((COOLDOWN_DAYS * 86400))

  if ((age_seconds < cooldown_seconds)); then
    printf '%s %s is available but remains in the %s-day cooldown (pinned: %s)\n' \
      "$input_name" "$latest" "$COOLDOWN_DAYS" "$pinned"
    return
  fi

  if is_blocked_release "$input_name" "$latest"; then
    printf '%s stable release %s is blocked from adoption; pin held at %s (see %s)\n' \
      "$input_name" "$latest" "$pinned" "$(basename "$BLOCKED_RELEASES_FILE")"
    return
  fi

  printf 'error: %s stable release %s is past cooldown; pinned release is %s\n' \
    "$input_name" "$latest" "$pinned" >&2
  FAILURES=$((FAILURES + 1))
}

check_npm_release() {
  local package_name="$1"
  local pinned metadata latest published published_epoch now age_seconds cooldown_seconds eligible
  local pinned_published

  if ! pinned="$(jq -ser --arg pkg "$package_name" \
    'map(.dependencies // {}) | add | .[$pkg] // empty' \
    "$DOTFILES_DIR/agent-tools/package.json" "$DOTFILES_DIR/firstmate-tools/package.json")"; then
    printf 'error: could not read pinned version for %s from the npm manifests\n' \
      "$package_name" >&2
    FAILURES=$((FAILURES + 1))
    return
  fi

  if ! metadata="$("$NPM_BIN" view "$package_name" --json 2>/dev/null)"; then
    printf 'error: could not fetch npm metadata for %s with %s\n' \
      "$package_name" "$NPM_BIN" >&2
    FAILURES=$((FAILURES + 1))
    return
  fi
  # npm 12 may wrap a single package's view response in a one-element array.
  # Normalize that wire shape while remaining fail-closed for any ambiguous or
  # malformed response.
  if ! metadata="$(jq -ce '
    if type == "object" then .
    elif type == "array" and length == 1 and (.[0] | type) == "object" then .[0]
    else error("expected one npm package metadata object")
    end
  ' <<<"$metadata" 2>/dev/null)"; then
    printf 'error: malformed npm metadata for %s\n' "$package_name" >&2
    FAILURES=$((FAILURES + 1))
    return
  fi
  latest="$(jq -r '.["dist-tags"].latest // empty' <<<"$metadata")"
  published="$(jq -r --arg v "$latest" '.time[$v] // empty' <<<"$metadata")"

  if [[ -z "$latest" || -z "$published" ]]; then
    printf 'error: incomplete npm metadata for %s\n' "$package_name" >&2
    FAILURES=$((FAILURES + 1))
    return
  fi

  pinned_published="$(jq -r --arg v "$pinned" '.time[$v] // empty' <<<"$metadata")"
  if [[ -z "$pinned_published" ]]; then
    printf 'error: npm metadata does not contain pinned release %s %s\n' "$package_name" "$pinned" >&2
    FAILURES=$((FAILURES + 1))
    return
  fi
  check_pinned_cooldown "$package_name" "$pinned" "$pinned" "$pinned_published" || return

  if [[ "$pinned" == "$latest" ]]; then
    printf '%s is on the latest stable release (%s)\n' "$package_name" "$pinned"
    return
  fi

  published_epoch="$(node -e \
    'const value = Date.parse(process.argv[1]); if (!Number.isFinite(value)) process.exit(1); console.log(Math.floor(value / 1000));' \
    "$published")"
  now="$NOW_EPOCH"
  age_seconds=$((now - published_epoch))
  cooldown_seconds=$((COOLDOWN_DAYS * 86400))

  # A curated npm release can be held out of adoption because it is broken
  # upstream or widens capability beyond its reviewed TRUST.md description. Gather
  # this package's block list so the eligible-release scan skips it, mirroring the
  # flake-tool path (check_release / is_blocked_release).
  local blocked_versions
  blocked_versions="$(jq -r --arg dependency "$package_name" '
    [.blocked[]? | select(.dependency == $dependency) | .blocked_version] | join(",")
  ' "$BLOCKED_RELEASES_FILE" 2>/dev/null || true)"

  # A newly published latest release must not hide an older release that has
  # already completed the cooldown. Select the highest stable eligible version
  # above the pin, skipping any release named in the block list.
  eligible="$(node -e '
    const metadata = JSON.parse(process.argv[1]);
    const pinned = process.argv[2].split(".").map(Number);
    const cutoff = Number(process.argv[3]) * 1000;
    const blocked = new Set((process.argv[4] || "").split(",").filter(Boolean));
    const parse = value => /^\d+\.\d+\.\d+$/.test(value)
      ? value.split(".").map(Number)
      : null;
    const compare = (a, b) => a[0] - b[0] || a[1] - b[1] || a[2] - b[2];
    const candidates = (metadata.versions || [])
      .map(value => ({ value, parsed: parse(value), published: Date.parse(metadata.time?.[value]) }))
      .filter(item => item.parsed && Number.isFinite(item.published) && item.published <= cutoff)
      .filter(item => compare(item.parsed, pinned) > 0)
      .sort((a, b) => compare(b.parsed, a.parsed));
    const adoptable = candidates.filter(item => !blocked.has(item.value));
    if (adoptable[0]) {
      process.stdout.write(adoptable[0].value);
    } else if (candidates[0]) {
      // Every eligible release above the pin is blocked; name the highest so the
      // held state is legible, matching the flake-tool block message.
      process.stdout.write("BLOCKED:" + candidates[0].value);
    }
  ' "$metadata" "$pinned" "$((now - cooldown_seconds))" "$blocked_versions")"

  if [[ "$eligible" == BLOCKED:* ]]; then
    printf '%s stable release %s is blocked from adoption; pin held at %s (see %s)\n' \
      "$package_name" "${eligible#BLOCKED:}" "$pinned" "$(basename "$BLOCKED_RELEASES_FILE")"
    return
  fi

  if [[ -n "$eligible" ]]; then
    printf 'error: %s stable release %s is past cooldown; pinned release is %s\n' \
      "$package_name" "$eligible" "$pinned" >&2
    FAILURES=$((FAILURES + 1))
    return
  fi

  if ((age_seconds < cooldown_seconds)); then
    printf '%s %s is available but remains in the %s-day cooldown (pinned: %s)\n' \
      "$package_name" "$latest" "$COOLDOWN_DAYS" "$pinned"
    return
  fi

  printf 'error: %s stable release %s is past cooldown; pinned release is %s\n' \
    "$package_name" "$latest" "$pinned" >&2
  FAILURES=$((FAILURES + 1))
}

# Tier B: flake-pinned workflow tools.
check_release treehouse kunchenguid/treehouse
check_release no-mistakes kunchenguid/no-mistakes

# Tier A: npm-pinned privileged tools.
check_npm_release gh-axi
check_npm_release chrome-devtools-axi
check_npm_release quota-axi

if ((FAILURES > 0)); then
  exit 1
fi
