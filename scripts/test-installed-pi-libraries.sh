#!/usr/bin/env bash
# Intent (the chosen fix for the libraries bundled inside Pi): the `pi` command
# runs the library versions agent-tools pins, keeps using the proxy variables for
# sign-ins, and a rolling Pi release is neither left unable to start nor held
# back by those pins.
# Takes an npm prefix holding a fresh Pi install and leaves it switched over.
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
USE="$DOTFILES_DIR/scripts/use-installed-pi-libraries.sh"
MANIFEST="$DOTFILES_DIR/agent-tools/package.json"

prefix="$(cd "${1:?usage: test-installed-pi-libraries.sh <npm prefix holding Pi>}" && pwd -P)"
package="$prefix/node_modules/@earendil-works/pi-coding-agent"
node_bin="$(node -p process.execPath)"

work="$(mktemp -d)"
work="$(cd "$work" && pwd -P)"
server=""
cleanup() {
  [[ -z "$server" ]] || kill "$server" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

fail() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

version="$(jq -er '.version' "$package/package.json")"

cp -R "$prefix" "$work/broken"
broken="$work/broken/node_modules/@earendil-works/pi-coding-agent"
start="$(jq -er '.bin.pi' "$broken/package.json")"
cp "$broken/$start" "$work/shipped-start"

# Bug fixed: a copy that failed partway lost the only saved start file.
mkdir "$work/short-copy"
cat >"$work/short-copy/cp" <<'EOF'
#!/usr/bin/env bash
[[ "$1" != *pi-installed-libraries.mjs ]] || { head -c 100 "$1" >"$2"; exit 1; }
exec /bin/cp "$@"
EOF
chmod +x "$work/short-copy/cp"
if PATH="$work/short-copy:$PATH" "$USE" "$work/broken" >"$work/short.log" 2>&1; then
  fail "reported success after a copy that failed partway"
fi
cmp -s "$work/shipped-start" "$broken/$start" || fail "a partial copy left Pi's own start file lost"

# A later release may stop publishing the entry point the replacement imports.
jq 'del(.exports["."])' "$broken/package.json" >"$work/package.json"
cp "$work/package.json" "$broken/package.json"
if "$USE" "$work/broken" >"$work/broken.log" 2>&1; then
  fail "switched a Pi that has no published entry point"
fi
grep -q 'does not start from its installed packages' "$work/broken.log" ||
  fail "failed for another reason: $(cat "$work/broken.log")"
cmp -s "$work/shipped-start" "$broken/$start" || fail "Pi's own start file was not restored"
[[ "$(PI_OFFLINE=1 "$work/broken/node_modules/.bin/pi" --version)" == "$version" ]] ||
  fail "pi does not start after the failed switch"

"$USE" "$prefix"

cat >"$work/trace.mjs" <<'EOF'
import { appendFileSync, readFileSync } from "node:fs";
import { registerHooks } from "node:module";

registerHooks({
  load(url, context, next) {
    const library = url.match(/^(file:.*\/node_modules\/(undici|minimatch|ws))\//);
    if (library) {
      const { version } = JSON.parse(readFileSync(new URL(`${library[1]}/package.json`)));
      appendFileSync(process.env.LOADED, `${library[2]} ${version}\n`);
    }
    if (url.includes("/pi-coding-agent/dist/bundle/chunks/")) {
      appendFileSync(process.env.LOADED, "pi-bundle\n");
    }
    return next(url, context);
  },
});
EOF

# A Google model, so that ws loads: Google's client library imports it.
# The same server is the proxy, which records each connection and refuses it.
cat >"$work/stand-in.mjs" <<'EOF'
import { appendFileSync, writeFileSync } from "node:fs";
import { createServer } from "node:http";

const reply = {
  candidates: [{ content: { role: "model", parts: [{ text: "stand-in reply" }] }, finishReason: "STOP" }],
};
const server = createServer((request, response) => {
  request.resume().on("end", () => {
    response.writeHead(200, { "content-type": "text/event-stream" });
    response.end(`data: ${JSON.stringify(reply)}\n\n`);
  });
});
server.on("connect", (request, socket) => {
  appendFileSync(process.argv[3], `${request.url}\n`);
  socket.end("HTTP/1.1 502 Bad Gateway\r\n\r\n");
});
server.listen(0, "127.0.0.1", () => writeFileSync(process.argv[2], String(server.address().port)));
EOF
"$node_bin" "$work/stand-in.mjs" "$work/port" "$work/proxied" &
server=$!
for _ in $(seq 1 100); do
  [[ -s "$work/port" ]] && break
  sleep 0.1
done
[[ -s "$work/port" ]] || fail "the model stand-in did not start"

mkdir -p "$work/home/.pi/agent"
jq -n --arg url "http://127.0.0.1:$(cat "$work/port")/v1beta" \
  '{providers: {"stand-in": {baseUrl: $url, apiKey: "none", api: "google-generative-ai", models: [{id: "m"}]}}}' \
  >"$work/home/.pi/agent/models.json"

isolated=(env -u HTTP_PROXY -u HTTPS_PROXY -u http_proxy -u https_proxy -u NO_PROXY -u no_proxy
  -u ANTHROPIC_API_KEY -u ANTHROPIC_OAUTH_TOKEN -u PI_CODING_AGENT_DIR HOME="$work/home" PI_OFFLINE=1)
answer="$(cd "$work" && "${isolated[@]}" LOADED="$work/loaded" \
  "$node_bin" --import "$work/trace.mjs" "$prefix/node_modules/.bin/pi" \
  --provider stand-in --model m --no-session -p "say hello" </dev/null)"
[[ "$answer" == "stand-in reply" ]] || fail "pi did not print the model's reply: $answer"

! grep -qx 'pi-bundle' "$work/loaded" || fail "pi still runs its bundle"
for library in undici minimatch ws; do
  pin="$(jq -er --arg library "$library" \
    '.overrides["@earendil-works/pi-coding-agent"][$library] // .overrides[$library]' "$MANIFEST")"
  loaded="$(awk -v library="$library" '$1 == library {print $2}' "$work/loaded" | sort -u)"
  [[ "$loaded" == "$pin" ]] ||
    fail "pi loaded $library '$loaded' where agent-tools pins $pin"

  declared="$(jq -r --arg library "$library" '.dependencies[$library] // empty' "$package/package.json")"
  newest="$(printf '%s\n%s\n' "${declared#[\^~]}" "$pin" | sort -V | tail -n 1)"
  [[ "$newest" == "$pin" ]] ||
    fail "agent-tools pins $library $pin, older than the $declared that Pi $version declares: remove the pin"
done

# Pi's own start file sends a sign-in's token refresh through the proxy variables.
jq -n '{anthropic: {type: "oauth", access: "made-up", refresh: "made-up", expires: 0}}' \
  >"$work/home/.pi/agent/auth.json"
# The check reports an invalid sign-in and fails, since the proxy refuses it.
(cd "$work" && "${isolated[@]}" HTTPS_PROXY="http://127.0.0.1:$(cat "$work/port")" \
  "$node_bin" "$prefix/node_modules/.bin/pi" auth check --provider anthropic </dev/null >/dev/null) || true
[[ -s "$work/proxied" ]] || fail "pi auth check did not use the proxy"

printf 'pi %s runs the pinned undici, minimatch and ws, and pi auth uses the proxy\n' "$version"
