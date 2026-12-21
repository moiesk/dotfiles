#!/usr/bin/env bash
# The before tree pins parse5 8.0.1, the version GHSA-wp8c-jm64-5g84 names and
# the lockfile resolved before the override. A plain lockfile refresh can
# select 8.1.1 from lavish-axi's ^8.0.1 range, so the pin has to be explicit
# or this gate would no longer see the advisory it exists to reject.
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
AUDIT="$DOTFILES_DIR/scripts/npm-audit.sh"
ADVISORY="GHSA-wp8c-jm64-5g84"
FIXED_PARSE5="8.1.1"

if command -v mise >/dev/null 2>&1; then
  run_npm=(mise exec -- npm)
  run_node=(mise exec -- node)
else
  run_npm=(npm)
  run_node=(node)
fi

work="$(mktemp -d)"
lavish_bin=""
lavish_state=""
lavish_port=""
cleanup() {
  if [[ -n "$lavish_bin" && -n "$lavish_state" && -n "$lavish_port" ]]; then
    LAVISH_AXI_STATE_DIR="$lavish_state" \
      LAVISH_AXI_HOST=127.0.0.1 \
      LAVISH_AXI_PORT="$lavish_port" \
      LAVISH_AXI_NO_OPEN=1 \
      LAVISH_AXI_TELEMETRY=0 \
      "$lavish_bin" stop >/dev/null 2>&1 || true
  fi
  rm -rf "$work"
}
trap cleanup EXIT

fail() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

prepare_prefix() {
  local dest="$1"
  mkdir -p "$dest"
  cp "$DOTFILES_DIR/agent-tools/package.json" "$dest/package.json"
  cp "$DOTFILES_DIR/agent-tools/package-lock.json" "$dest/package-lock.json"
  cp "$DOTFILES_DIR/agent-tools/.npmrc" "$dest/.npmrc"
}

npm_ls_parse5() {
  local prefix="$1"
  "${run_npm[@]}" ls parse5 --prefix "$prefix" --all
}

before="$work/before"
prepare_prefix "$before"
jq '.overrides.parse5 = "8.0.1"' "$before/package.json" >"$before/package.json.next"
mv "$before/package.json.next" "$before/package.json"
(
  cd "$before"
  "${run_npm[@]}" install --package-lock-only --ignore-scripts
  "${run_npm[@]}" ci --ignore-scripts
)
before_ls="$(npm_ls_parse5 "$before")"
[[ "$before_ls" == *"parse5@8.0.1"* ]] || fail "before tree did not install parse5 8.0.1: $before_ls"
set +e
before_audit="$("$AUDIT" "$before" 2>&1)"
before_status=$?
set -e
[[ "$before_status" -ne 0 ]] || fail "vulnerable tree was accepted: $before_audit"
[[ "$before_audit" == *"$ADVISORY"* ]] || fail "vulnerable tree failed without $ADVISORY ($before_status): $before_audit"

override="$(jq -r '.overrides.parse5 // empty' "$DOTFILES_DIR/agent-tools/package.json")"
[[ "$override" == "$FIXED_PARSE5" ]] || fail "agent-tools override is '$override', expected $FIXED_PARSE5"
locked_parse5="$(jq -r '.packages["node_modules/parse5"].version' "$DOTFILES_DIR/agent-tools/package-lock.json")"
locked_entities="$(jq -r '.packages["node_modules/entities"].version' "$DOTFILES_DIR/agent-tools/package-lock.json")"
[[ "$locked_parse5" == "$FIXED_PARSE5" ]] || fail "lockfile parse5 is $locked_parse5, expected $FIXED_PARSE5"
[[ "$locked_entities" == 9.* ]] || fail "lockfile entities is $locked_entities, expected major 9"

after="$work/after"
prepare_prefix "$after"
(cd "$after" && "${run_npm[@]}" ci --ignore-scripts)
after_ls="$(npm_ls_parse5 "$after")"
[[ "$after_ls" == *"parse5@${FIXED_PARSE5}"* && "$after_ls" == *"overridden"* ]] ||
  fail "fixed tree did not install the parse5 override: $after_ls"
entities_ls="$("${run_npm[@]}" ls entities --prefix "$after" --all)"
[[ "$entities_ls" == *"entities@${locked_entities}"* ]] ||
  fail "fixed tree entities did not match the lockfile ($locked_entities): $entities_ls"
after_audit="$("$AUDIT" "$after")"
[[ "$after_audit" == *"npm audit passed: $after"* ]] || fail "fixed tree audit did not pass: $after_audit"

html="$work/artifact.html"
cat >"$html" <<'EOF'
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>Parse5 override smoke</title>
</head>
<body>
  <p>Named entity &amp; must survive the entities major bump.</p>
  <div class="mermaid">flowchart LR
  A["a &amp; b"] --> B</div>
</body>
</html>
EOF

lavish_bin="$after/node_modules/.bin/lavish-axi"
lavish_state="$work/lavish-state"
lavish_port="$("${run_node[@]}" -e 'const net=require("net"); const server=net.createServer(); server.listen(0,"127.0.0.1",()=>{process.stdout.write(String(server.address().port)); server.close();});')"
mkdir -p "$lavish_state"
lavish_env=(
  env
  LAVISH_AXI_STATE_DIR="$lavish_state"
  LAVISH_AXI_HOST=127.0.0.1
  LAVISH_AXI_PORT="$lavish_port"
  LAVISH_AXI_NO_OPEN=1
  LAVISH_AXI_TELEMETRY=0
)
open_output="$("${lavish_env[@]}" "$lavish_bin" "$html" --no-open)"
session_url="$(printf '%s\n' "$open_output" | grep -Eo 'http://127\.0\.0\.1:[0-9]+/session/[0-9a-f]{16}' | head -n 1)"
[[ -n "$session_url" ]] || fail "lavish-axi did not print a loopback session URL: $open_output"
origin="${session_url%/session/*}"
key="${session_url##*/}"
handoff="$(curl -fsS -H "Origin: $origin" -H "Referer: $session_url" -X POST "$origin/api/$key/chrome-loads/begin")"
chrome_token="$(jq -er '.chrome_load_token' <<<"$handoff")"
load="$(curl -fsS -H "Origin: $origin" -H "Content-Type: application/json" -X POST "$origin/api/$key/artifact-loads/begin" --data "$(jq -n --arg token "$chrome_token" '{chrome_load_token:$token, request_id:"parse5-smoke", request_sequence:1}')")"
token="$(jq -er '.artifact_load_token' <<<"$load")"
revision="$(jq -er '.artifact_revision' <<<"$load")"
artifact="$(curl -fsS "$origin/artifact/$key/index.html?artifact_load_token=$(jq -rn --arg token "$token" '$token|@uri')&artifact_revision=$revision")"
[[ "$artifact" == *"</script></body>"* && "$artifact" == *'src="/sdk.js?key='* ]] ||
  fail "served artifact did not inject the SDK before the closing body tag"
sources="$(curl -fsS "$origin/api/$key/mermaid-sources")"
mermaid="$(jq -er '.sources[0].source' <<<"$sources")"
[[ "$mermaid" == *"flowchart LR"* && "$mermaid" == *"a & b"* && "$mermaid" != *"&amp;"* ]] ||
  fail "mermaid source was not decoded through entities: $mermaid"
"${lavish_env[@]}" "$lavish_bin" stop >/dev/null
if curl -fsS "$origin/health" >/dev/null 2>&1; then
  fail "lavish server still listening after stop"
fi
lavish_bin=""

printf '%s\n' 'parse5 override audit and lavish render tests passed'
