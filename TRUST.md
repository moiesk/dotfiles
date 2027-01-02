# Trust inventory

This repository wires third-party tooling directly into the agent harnesses and
the macOS build. This file inventories the direct upstream trust decisions the
repository makes: agent tools and support libraries, deliberately added
editor/plugin upstreams, and foundational build inputs. It records the
capability each one is granted and states why it is trusted, so an adopter can
see — at a glance — how much power flows from where before applying any of this
to their own machine. Transitive package-manager dependencies and inherited
plugin graphs are represented by their lockfiles or upstream manifests rather
than repeated row by row; explicitly scoped exceptions are called out below.

## The overarching stance: a consciously accepted single point of failure

Nine of the upstreams below are published by a **single** account,
[`kunchenguid`](https://github.com/kunchenguid). That includes the most
privileged tools in the stack (GitHub write, browser control, git push + PR)
**and** the agent distro that supervises the whole system (`firstmate`, on the
mini only). This
concentration is a **deliberate, accepted** single point of failure. If that one
account were compromised or turned hostile, it could reach a large share of what
runs here.

The chosen mitigation is **tiered gating + disclosure, not de-concentration.**
There is **no vendoring** and no attempt to spread trust across more publishers.
Instead:

- Third-party source inputs and npm agent tools/support packages are **pinned**
  to an exact release/commit in [`flake.lock`](flake.lock) or
  [`agent-tools/package.json`](agent-tools/package.json) (and
  [`firstmate-tools/package.json`](firstmate-tools/package.json) for the
  mini-only npm tools). Rolling exceptions are
  called out below. A new upstream release does nothing until the matching pin
  is moved on purpose. See the first-party harness stance and the foundational
  Nix inputs below for exceptions.
  <!-- markdownlint-disable-next-line MD033 -->
- <a id="nvim-stance"></a>Neovim plugins are **disclosed but not pinned**.
  This bullet is the single authoritative statement of that stance; every other
  mention in this file points back here. lazy.nvim applies its `lazy-lock.json`
  only on an explicit `:Lazy restore`, so a fresh install clones the plugin's
  branch head and rewrites the lockfile to whatever it fetched. It never holds
  a release back, so this repository does not track it (see `.gitignore`).
  Neovim plugins are disclosed by upstream and purpose instead, under
  [Neovim plugins](#neovim-plugins).
- The privileged and code-exec/workflow tiers (A and B below) sit behind a
  **cooldown + review gate**: `scripts/check-privileged-tool-releases.sh` only
  surfaces a newer stable release after a **seven-day cooldown**
  (`TOOL_UPDATE_COOLDOWN_DAYS`, default 7), so a freshly-published — possibly
  malicious — release is not ordinarily adopted on the day it drops. The only
  early-adoption path is the exact-commit Firstmate dependency-floor exception
  described below; package-only updates still wait.
- This document is the disclosure half: the trust is written down, tiered, and
  reviewable rather than implicit.

Rolling third-party exceptions are explicit: oMLX and Octomon are disclosed
in Tier C, while `firstmate` has a dedicated **accept-as-rolling** section
because it supervises the agent harnesses. The Neovim upstreams sit outside the
tiers entirely, under the [disclosed-but-not-pinned stance](#nvim-stance).

### First-party harnesses — deliberately rolling ⚠️

The agent harnesses this repo treats as **first-party** are **deliberately
not pinned**. They roll to the latest published release, with **no pin and no
cooldown** (decisions #34/#36, the OMP adoption decision, the Grok Build
adoption decision, and the Antigravity CLI adoption decision).

Claude Code, Codex and Grok Build, and on the laptop the Antigravity CLI, are
installed per account by `scripts/install-agent-clis.sh`, which
`scripts/post-switch.sh` runs on every rebuild. Each copy also updates itself
between rebuilds. Their sources and checks:

- Claude Code: `https://claude.ai/install.sh` downloads from
  `downloads.claude.ai` and checks a manifest SHA-256. The tracked channel is
  `autoUpdatesChannel` = `latest`.
- Codex: `https://chatgpt.com/codex/install.sh` downloads from
  `releases.openai.com`, falls back to GitHub, and checks SHA-256 digests.
- Grok Build: `https://x.ai/cli/unified/install.sh` downloads from
  `x.ai/cli/unified`, falls back to Google Cloud Storage, and checks a
  `.sha256` file. The installer also links `gork`, `agent-host` and
  `cursor-agent` where that name is free.
- Antigravity CLI: `https://antigravity.google/cli/install.sh` reads a release
  manifest from Google's updater service on Cloud Run
  (`antigravity-cli-auto-updater-974169037036.us-central1.run.app`), downloads
  from `storage.googleapis.com/antigravity-public`, and checks the manifest's
  SHA-512. `scripts/check-official-agy.sh` then checks the signing identity
  Google gives its Antigravity CLI before the binary replaces anything. The
  installer runs with a throwaway home folder, because it otherwise edits shell
  startup files.

OMP remains the formula from
[`can1357/homebrew-tap`](https://github.com/can1357/homebrew-tap).
Pi remains the npm runtime (`@earendil-works/pi-coding-agent`). All of these
are **absent from the third-party inventory below** — they carry no rows.

Pi remains rolling, but `agent-tools/package.json` overrides its transitive
`undici` to 8.14.1 and `minimatch` to 11.0.25, and its `ws` 8.23.4 override
reaches Pi's copy too. Pi's own `pi` command runs a prebuilt `dist/bundle/` with
those libraries compiled in, which no override changes. So
`scripts/use-installed-pi-libraries.sh`, run by `scripts/post-switch.sh`,
replaces that start file with one that runs Pi through its published package
entry point, from the copies under `node_modules` that the audit gate reads.
The cost is that `pi` is no longer the build Pi ships: it starts more slowly,
the replacement repeats Pi's own startup lines, so startup work a later release
adds there is missed. A release that no longer starts this way gets its own
file back; the rebuild warns, finishes and fails its closing doctor check. That
check reads only the account running the rebuild, so on the mini a failure in
the `agent` account alone shows just the warning. Pi's `rpc-entry` export, which
nothing here runs, stays bundled.
In Pi 1.12.0 the overrides fix GHSA-p9q2-3w37-w9wr (`minimatch`), thirteen
`undici` 8.12.4 advisories and four `ws` 8.23.1 advisories. Remove the two Pi
overrides and the replacement once a Pi release bundles the fixed libraries.

Grok Build is xAI's terminal coding agent
([`x.ai/build`](https://x.ai/build)). The unified installer puts the binaries
under `~/.grok` and links `grok` and `agent` into `~/.local/bin`. As a full
coding agent it has the same reach as the others in this group: it runs as
the local user, reads and writes the working tree, executes commands, and manages
its own credentials and state. See [agent settings guidance](README.md#agent-instructions)
for what this repository manages.

`antigravity-cli` is Google's Antigravity terminal coding agent
([`antigravity.google`](https://antigravity.google/product/antigravity-cli)),
installed as `~/.local/bin/agy`. As a full coding agent it has the same reach as
the others in this group: it runs as the local user, reads and writes the
working tree, executes commands, and holds Google account credentials in the
macOS Keychain plus its own settings and state under
`~/.gemini/antigravity-cli`.

The mini host (`hosts/mini.nix`) also installs two Anthropic desktop apps from
official homebrew-cask entries that download from `downloads.claude.ai`:
[`claude`](https://github.com/Homebrew/homebrew-cask/blob/HEAD/Casks/c/claude.rb),
the Claude desktop app, and
[`claude-duet`](https://github.com/Homebrew/homebrew-cask/blob/HEAD/Casks/c/claude-duet.rb),
Claude Duet. Both update themselves, so they roll like the harnesses above.
Claude Duet can read folders it is given and, with its computer-use beta turned
on, click and type in apps it is allowed. They run only in the mini's
non-admin `agent` account, which limits that reach to what the account can do.
The unrelated `duet` cask (Duet Display, which needs a kernel extension) is
deliberately not used.

The mini also installs Google Chrome from the official
[`google-chrome`](https://github.com/Homebrew/homebrew-cask/blob/HEAD/Casks/g/google-chrome.rb)
homebrew-cask entry, which downloads Google's current stable build from
`dl.google.com`. The cask records no checksum (`sha256 :no_check`) and names
no versioned download, so Homebrew cannot hold a release back. Chrome
therefore rolls like the apps above, with no pin and no cooldown, and each
rebuild upgrades it to that build. It is the installed Chrome that
`chrome-devtools-axi` launches by default, so on the mini agents drive it as
the `agent` account.

The asymmetry is intentional, not an oversight. These are first-party /
lab-grade vendors shipping frequent bug-fixes to daily-driver tools, so holding
a new release through a cooldown would mostly *delay the fixes the cooldown exists
to deliver* — for these upstreams rolling is the safer path. OMP, Grok Build,
and the Antigravity CLI receive the same treatment as Pi. Outside this
first-party harness group, rolling upstreams remain disclosed in their
capability tier or dedicated stance: oMLX sits in Tier C, Neovim plugins
follow their separate stance, and
`firstmate` follows its own accept-as-rolling policy.

---

## Tier A — Privileged

Wired into **every** agent harness (`quota-axi` on the mini only). These can
act on GitHub, drive a real
browser, or access local provider auth, including delegated credential refresh.
A compromised Tier A tool is the highest-impact failure in the stack, so all
three sit **behind the cooldown/review gate** and are pinned to exact releases.

| Upstream | Pinned at | Capability granted | Why it is trusted |
|---|---|---|---|
| [`kunchenguid/gh-axi`](https://github.com/kunchenguid/gh-axi) | `gh-axi-v0.1.53` (flake input + npm `gh-axi@0.1.53`) | **GitHub write** — files/edits issues and PRs, merges, triggers workflows, manages Actions secrets/variables, raw API access, all under the local `gh` auth. Since 0.1.31 its `stack` command also reaches the **local Git work tree**: it is a non-interactive adapter over the separate [`github/gh-stack`](https://github.com/github/gh-stack) `gh` extension, which restacks and rebases branches in the current working directory. gh-axi ships no stack engine of its own and the command is inert unless that extension is installed, which this configuration does not install. Starting in 0.1.36 it can also: publish an existing **local repository** with `repo create --source <path> [--remote <name>] [--push]`, which delegates to `gh repo create` to add a Git remote to that local repository and push its content to the new GitHub repository; **upload local files** with `--attach <path>` on issue and PR create, edit, and comment, which reads the named local image or video files and uploads them as GitHub user-attachment assets (it requires `gh` 2.99.0 or newer and fails closed on older `gh`); run whatever executable the **`GH_BIN` environment variable** names in place of `gh` for every call; and **bypass merge requirements** with `pr merge --admin`, which passes `gh`'s administrator override of branch-protection rules wherever the local `gh` auth holds admin rights. | Pinned to an exact release; behind the cooldown/review gate. It is the sanctioned GitHub path for every agent, so its behavior is exercised constantly and any regression surfaces fast. The delegated stack extension is first-party GitHub, and the Git mutation it performs stays inside the repository the agent is already working in. The captain approved the 0.1.36 expansion (local-repository publish and push, local media uploads, the `GH_BIN` override, and admin merges) on 2026-10-16 after source review; each is an explicit per-invocation choice under the same local `gh` auth. |
| [`kunchenguid/chrome-devtools-axi`](https://github.com/kunchenguid/chrome-devtools-axi) | `chrome-devtools-axi-v0.1.46` (flake input + npm `chrome-devtools-axi@0.1.46`) | **Browser control** — navigates, clicks, fills forms, runs arbitrary JavaScript, and reads console/network in a real Chrome session. Two environment overrides **run a named local program** in place of the default: `CHROME_DEVTOOLS_AXI_MCP_PATH` runs the named script under the tool's Node runtime in place of the `chrome-devtools-mcp` server, and starting in 0.1.40 `CHROME_DEVTOOLS_AXI_EXECUTABLE_PATH` launches whatever binary it names as the browser in place of the installed Chrome (only when the tool launches the browser itself, the default isolated and `CHROME_DEVTOOLS_AXI_USER_DATA_DIR` modes; ignored when attaching to a running browser). | Pinned to an exact release; behind the cooldown/review gate. Scoped to a driven browser session rather than the whole machine. Both overrides act only when the environment sets them, which this configuration does not. The captain approved disclosing them and adopting 0.1.40 on 2026-10-19 after source review. |
| [`kunchenguid/quota-axi`](https://github.com/kunchenguid/quota-axi) | `quota-axi-v0.1.77` (flake input + npm `quota-axi@0.1.77`); mini only | **Reads local provider credentials, queries provider quota APIs, executes vendor CLIs, and can delegate credential refresh** — reports Claude/Codex/Cursor/Copilot/Grok/Kimi/Z.AI/Antigravity/Alibaba/OpenCode Zen/CommandCode/MiniMax/DeepSeek/OpenRouter/ElevenLabs/Devin/Muse/Higgsfield quota windows and MiMo credential presence. For most providers it reads credentials from on-disk auth and calls first-party quota or credential-liveness endpoints (`api.anthropic.com`, `api2.cursor.sh`, `api.github.com`, `api.kimi.com`, `grok.com`, …); the Grok path can also read Pi's stored xAI OAuth credential, and starting in 0.1.35 the Codex path reads Pi's stored OAuth credential at `~/.pi/agent/auth.json`. Starting in 0.1.34 the OpenCode Zen provider reads `~/.local/share/opencode/auth.json` — and its `$XDG_DATA_HOME/opencode/auth.json` and `%LOCALAPPDATA%\opencode\auth.json` equivalents — and calls `https://opencode.ai/zen/go/v1/usage`. Also starting in 0.1.34, the Alibaba provider resolves a local `bl` binary and executes `bl usage token-plan --output json` on the **ordinary quota-reporting path**; that vendor CLI execution is outside the earlier credential-refresh-only boundary and `--no-credential-refresh` does **not** disable it. Antigravity has no on-disk quota file, so quota-axi runs `ps` to find its local process and read the `--extension_server_port` and `--extension_server_csrf_token` arguments, runs `lsof` to confirm that port is listening, then calls that endpoint on `127.0.0.1` with the discovered token. When `agy` is on PATH, quota-axi also runs `agy -p /quota --output-format json` on the ordinary quota-reporting path. Starting in 0.1.46, the Copilot path can also read the `github.com` OAuth token stored in GitHub CLI's plaintext `hosts.yml`; starting in 0.1.49, an explicit `--allow-keychain-prompt` can read the selected Copilot CLI account's token from the macOS Keychain or Windows Credential Manager and records a local consent marker. Versions 0.1.47–0.1.53 add the CommandCode, MiniMax, MiMo, DeepSeek, OpenRouter, ElevenLabs, and Devin sources to the default provider set. Those paths read provider-specific environment variables and, where supported, Pi, OMP, vendor CLI, or Devin credential files; they call `api.commandcode.ai`, MiniMax's configured HTTPS API (defaulting to `api.minimax.io` or `api.minimaxi.com`), `api.deepseek.com`, `openrouter.ai`, `api.elevenlabs.io`, and Devin's validated HTTPS origin (defaulting to `server.codeium.com`). MiMo only reports whether its Pi-owned key is configured. Starting in 0.1.55, the default provider set also includes Muse (Meta's Muse Code CLI): it reads `${XDG_CONFIG_HOME:-~/.config}/muse/auth.json` and `META_API_KEY`; on macOS it runs `security find-generic-password` on ordinary calls to probe for the `ai.meta.dev.credentials` Keychain item without reading it, and reads that secret only with `--allow-keychain-prompt` or an existing consent marker; and it calls `POST https://api.meta.ai/muse-code/key`, Muse's only quota read, which can cause a Model API key to be **issued server-side** on first use. quota-axi discards the returned key and sends at most one such request per credential every five minutes. Also starting in 0.1.48, the explicit `--allow-claude-inference` path spawns a constrained `claude` request that may spend up to $0.05 to recover rate-limit headers; it is off by default. Starting in 0.1.32, quota and model reports default to delegated refresh after a stored, refreshable access token is expired and definitively rejected: quota-axi can spawn `claude doctor`, `grok models`, or the existing Codex app-server probe, and those vendor-owned commands may rewrite or clear their on-disk credential stores. `--no-credential-refresh` disables those refresh delegates — but not the Alibaba quota-path `bl` execution — and the `auth` command remains read-only. Starting in 0.1.58, the default provider set also includes Higgsfield: when a local `higgsfield` binary is on `PATH`, quota-axi executes the vendor CLI on the **ordinary quota-reporting path** — `higgsfield account status --json`, `higgsfield account transactions --json --size 100`, and `higgsfield generate list --json --size 20`, each with a 15-second timeout — and `--no-credential-refresh` does **not** disable it; it reads no new credential files or environment variables and calls no new endpoints directly, and the `auth` command only checks that the binary is present. Starting in 0.1.60, an opt-in `--tui --theme system` (or `QUOTA_AXI_THEME=system`) probes the OS appearance preference on each TUI refresh by running `defaults read -g AppleInterfaceStyle` on macOS (`reg query` of `AppsUseLightTheme` on Windows, `gsettings get org.gnome.desktop.interface color-scheme` on Linux) with a 500 ms timeout; it reads nothing else and never runs on the TOON or JSON paths. Starting in 0.1.61, an opt-in `QUOTA_AXI_CLAUDE_PROFILES` (a path-delimiter-separated list of absolute Claude config directories) reports each Claude profile as its own lane and so reads credential stores beyond the selected profile: the default `~/.claude` profile and its unsuffixed `Claude Code-credentials` Keychain item whenever it holds a credential, plus each listed directory's `.credentials.json` and Keychain item. It probes for them with a file `stat` and one `security dump-keychain` metadata listing, reads each Keychain value only under that item's consent marker or `--allow-keychain-prompt` (writing that item's marker on success, so one prompted run can read and mark several Claude items), and keeps `CLAUDE_CODE_OAUTH_TOKEN`, delegated refresh, and `--allow-claude-inference` on the selected profile alone; unset, Claude stays a single lane. Starting in 0.1.63, an opt-in `QUOTA_AXI_CLAUDE_SWAP=1` (or `true`) replaces Claude's own credential reads with the third-party [claude-swap](https://github.com/realiti4/claude-swap): quota-axi resolves `cswap` on `PATH` and **executes** `cswap list --json` on the ordinary quota-reporting path, in its own process group with no stdin and an allowlisted environment (`HOME`, `PATH`, `USER`, `LOGNAME`, `SHELL`, temp-directory, locale, `TERM`, and `XDG_*` variables), and reports one lane per listed account from the account email, organization, and usage it prints; it takes no credential from claude-swap and sends no request of its own for those lanes. claude-swap **may renew the Claude credentials it manages** during that call, so after a 30-second wait quota-axi walks away and **leaves the child running** rather than signalling it. `--no-credential-refresh` and the `auth` command do not run it, and it takes precedence over `QUOTA_AXI_CLAUDE_PROFILES`. Starting in 0.1.65, the OpenCode Go provider also reads OpenCode 2.x's SQLite credential database by default, ahead of the legacy `auth.json`: it checks `~/.local/share/opencode/opencode.db` (and its `-wal` and `-shm` files) — or the file named by an `OPENCODE_DB` override, resolved against that data directory with an absolute value winning — and resolves `sqlite3` on `PATH` and **executes** `sqlite3 -readonly` with a 5-second timeout to select the active `opencode-go` row of its `credential` table, accepting only a literal API key. It runs on the **ordinary quota-reporting path** and in the `auth` command, `--no-credential-refresh` does **not** disable it, and without `sqlite3` the source is skipped; it calls no new endpoint. Starting in 0.1.68, an opt-in `QUOTA_AXI_COPILOT_HOST=<subdomain>.ghe.com` (any value that is not a `*.ghe.com` host is ignored) points the Copilot path at that GitHub Enterprise Cloud host instead of `github.com`: it reads that host's `oauth_token` from GitHub CLI's `hosts.yml` and its matching Copilot `apps.json` entry, sends it to `https://api.<subdomain>.ghe.com/copilot_internal/user`, and skips the github.com-only Copilot CLI Keychain source; unset, Copilot stays on `github.com`. Starting in 0.1.70, an opt-in `QUOTA_AXI_CODEX_HOMES` (a path-delimiter-separated list of absolute Codex home directories) reports each listed home as its own Codex lane and so reads Codex credential stores beyond the selected `$CODEX_HOME`: each listed home's `auth.json`, on the ordinary quota-reporting path and in the `auth` command. It resolves each listed path through `realpath`/`readlink` (following symlinks) only to deduplicate lanes, sends each listed home's token only to the existing `chatgpt.com` Codex usage endpoints, gives listed homes no Pi credential, CLI RPC fallback, or delegated refresh, and with `--full --json` names each home path as that lane's `accountLocator`; `--profile-only` ignores it, and unset, Codex keeps its single selected-home behavior. Starting in 0.1.73, an opt-in Magpie gateway can supply Claude, Codex, and Antigravity subscription quotas: whenever one of those providers is in scope (the default provider set), quota and `auth` probe for `$XDG_CONFIG_HOME/quota-axi/magpie.json` (default `~/.config/quota-axi/magpie.json`), or the absolute path named by `QUOTA_AXI_MAGPIE_CONFIG` (an empty value disables it); a missing default file is a no-op. When configured, quota-axi reads a bearer key from the absolute `tokenFile` path that config names and sends it as `Authorization: Bearer` in `GET {endpoint}/magpie/accounts` and `GET {endpoint}/magpie/quotas` (the `auth` command calls only the accounts endpoint) to a **user-configured endpoint** — any HTTPS host, which may be **remote and third-party**, or loopback HTTP — with redirects refused; loopback calls bypass `HTTP(S)_PROXY`, remote calls honor it. That gateway holds the provider credentials, so this is an exception to the first-party-endpoint boundary. Gateway rows are added to quota and auth reports and, through the config's `nativeAccountKeys`, can **replace** the native Claude, Codex, or Antigravity rows; gateway readings stay out of quota-axi's cache. `--profile-only` and `QUOTA_AXI_SNAPSHOT` bypass the gateway. This configuration creates no Magpie config and sets no `QUOTA_AXI_MAGPIE_CONFIG`. It reports quota and performs no routing. | Pinned to an exact release; behind the cooldown/review gate. The credential reads, process enumeration, loopback token, Grok endpoint, and default-on vendor CLI execution keep this tool in the privileged tier. The captain accepted the 0.1.32 credential-store mutation boundary. The captain approved this widened capability disclosure on 2026-09-13 when adopting 0.1.38, on the strength of three specific behaviors: the Alibaba `bl` execution on the ordinary quota path, the OpenCode Zen credential read and `opencode.ai` endpoint, and the Pi Codex OAuth credential read. The captain approved the 0.1.46–0.1.53 expansion on 2026-10-02 after source review of the added credential stores, provider endpoints, and opt-in Claude inference; 0.1.54 only adds opt-in cache reuse and does not widen that boundary. The captain approved the 0.1.55 Muse expansion on 2026-10-10 after source review of its credential reads, Keychain probe, and server-side key issuance; 0.1.56 and 0.1.57 add no further boundary change. The captain approved the 0.1.58 Higgsfield expansion after source review of its default-on vendor CLI execution. 0.1.59 only reports the Codex Business-seat `spend_control` cap from the existing usage response and adds no further boundary change. The captain approved the 0.1.60 opt-in appearance probe on 2026-10-16 after source review. The captain approved the 0.1.61 opt-in Claude multi-profile credential reads on 2026-10-21 after source review. The captain approved the 0.1.63 opt-in claude-swap execution, including its possible credential renewal and walk-away child, on 2026-10-26 after source review; 0.1.62 and 0.1.64 only add `--tui` account labels read from the existing user config file and add no further boundary change. The captain approved the 0.1.65 default-on, read-only OpenCode 2.x `opencode.db` read through local `sqlite3`, including the `OPENCODE_DB` override, on 2026-10-29 after source review. 0.1.66 only reports Antigravity's Gemini Argon buckets under their own window ids from the existing response and adds no further boundary change. 0.1.67 only raises its declared `undici` from 6.28.0 to 6.29.1 and adds no further boundary change. The captain approved the 0.1.68 opt-in GitHub Enterprise Cloud Copilot host, including its `*.ghe.com` credential read and endpoint, on 2026-11-03 after source review. 0.1.69 only limits reuse of stale cached Z.AI quota to the credential that produced it and adds no further boundary change. The captain approved the 0.1.70 opt-in Codex multi-home credential reads on 2026-12-04 after source review; 0.1.70's DeepSeek per-wallet `balances` report and Claude `--profile-only` soft-expiry status add no further boundary change. 0.1.71 only reports Muse's not-yet-reported usage windows as `usage_not_yet_reported` and ignores Antigravity's epoch reset sentinels, both from existing responses, and adds no further boundary change. 0.1.72 only keeps the TUI card title's `stale` and `reused` markers when a long title is truncated and adds no further boundary change. The captain approved the 0.1.73 opt-in Magpie gateway, including its default config-file probe, `tokenFile` bearer-key read, requests to a user-configured HTTPS (possibly remote) or loopback endpoint, and replacement of native rows, on 2026-12-18 after source review. 0.1.74 only raises its declared `undici` from 6.29.1 to 6.29.2 and adds no further boundary change. 0.1.75 only adds a `providers` command that lists the supported provider IDs without reading credentials or quota, and adds no further boundary change. 0.1.76 only changes how its short local probes are stopped: on macOS and Linux each runs in its own process group, so a timeout, an output overflow or an interrupt of quota-axi also ends what the probe started, and adds no further boundary change. 0.1.77 only adds an opt-in `QUOTA_AXI_CLAUDE_PROFILES_ONLY=1` that, with a nonempty `QUOTA_AXI_CLAUDE_PROFILES`, reports and reads credentials for the listed Claude profiles alone, and adds no further boundary change. quota-axi still declares the vulnerable `@toon-format/toon@2.1.0`, so the npm manifest narrowly overrides that transitive dependency to 2.3.1 for GHSA-p95v-992w-h6c3. The captain also accepted TOON 2.3's empty-array wire format (`key: []` instead of `key[0]:`); remove the override only after quota-axi adopts a non-vulnerable TOON release and its output contract is reviewed again. |

## Tier B — Code-exec / workflow

Can execute code and move commits into the world (git push + PR). Pinned and
**behind the cooldown/review gate** — `scripts/check-privileged-tool-releases.sh`
is written specifically around these two.

| Upstream | Pinned at | Capability granted | Why it is trusted |
|---|---|---|---|
| [`kunchenguid/treehouse`](https://github.com/kunchenguid/treehouse) | `v3.1.8` (flake input); mini only | **Code-exec / workflow** — provides disposable git worktrees that agents build and run code inside. | Pinned to an exact release; explicitly covered by the cooldown/review gate (`check_release treehouse …`). The captain adopted the 3.x line at `v3.1.8` on 2026-12-14 because Firstmate requires treehouse 3.0.1 or newer. **Known accepted risk:** [kunchenguid/treehouse#202](https://github.com/kunchenguid/treehouse/issues/202) is open and reproduces on `v3.1.8`. Since 3.1.0, a missing or wrong state key or a corrupt state file silently frees durable leases and hands them, with the previous holder's ignored files, to the next caller. **Rollback:** revert the pin to `v2.2.0`. The 2.x to 3.x pool-state migration was found reversible, so rollback needs no state surgery. Never delete `treehouse-state.key` while any 3.x binary may run. |
| [`kunchenguid/no-mistakes`](https://github.com/kunchenguid/no-mistakes) | `v1.106.1` (flake input, `flake = false`) | **git push + PR** — the validation pipeline that runs review/tests/lint and then pushes branches and opens pull requests. | Pinned to an exact release; explicitly covered by the cooldown/review gate (`check_release no-mistakes …`). It is the mandatory gate every change passes through, so its output is reviewed on every run. |

## Tier C — Low-capability

No direct GitHub write, push, browser control, credential access, or arbitrary
workflow execution in their configured use. Their lower blast radius does not
require the fail-closed privileged release checker.

| Upstream | Pinned at | Capability granted | Why it is trusted |
|---|---|---|---|
| [`kunchenguid/lavish-axi`](https://github.com/kunchenguid/lavish-axi) | `lavish-axi-v0.1.103` (flake input + npm `lavish-axi@0.1.103`) | Renders agent responses into reviewable HTML artifacts. Upstream 0.1.60+ automatically adds a Tailscale listener when available unless `LAVISH_AXI_HOST` is explicitly set; this managed configuration sets `LAVISH_AXI_HOST=127.0.0.1`, which disables automatic Tailscale binding and keeps the review server loopback-only by default. The `share` command preserves hosted publishing as an explicit opt-in. Starting in 0.1.103, an opt-in `LAVISH_AXI_ALLOW_FRAMING` (space-separated hostnames, wildcards ignored) lets pages on those hosts frame the review UI; unset, which is how this configuration leaves it, framing stays refused. | Pinned to an exact release; the managed loopback default prevents automatic network exposure, and hosted sharing remains output-only and explicitly initiated. lavish-axi 0.1.103 declares `parse5` ^8.0.1, and the lockfile had resolved 8.0.1. `agent-tools/package.json` overrides that transitive dependency to 8.1.1, which clears GHSA-wp8c-jm64-5g84. parse5 8.1.1 depends on `entities` ^9.0.0, so the lockfile also moves `entities` from 8.0.0 to 9.0.0. Remove the override when lavish-axi locks or declares parse5 >= 8.1.1. |
| [`kunchenguid/tasks-axi`](https://github.com/kunchenguid/tasks-axi) | `tasks-axi-v0.2.6` (flake input + npm `tasks-axi@0.2.6`); mini only | Manages a local, hand-editable `backlog.md` task list. | Pinned to an exact release; operates on a local text backlog, no privileged capability. |
| [`jundot/omlx`](https://github.com/jundot/omlx) | Homebrew formula (rolling; trusted tap + `autoUpdate` + `upgrade`) | **Local model serving** — when launched, reads local model files, downloads models and resources, writes settings, logs, and disk-backed caches, and exposes OpenAI-compatible and administration endpoints on localhost by default; optional clustering can connect to other Macs. | Owner-approved rolling exception for an open-source, Apache-licensed Apple Silicon inference server. The formula verifies the selected tagged source archive, but the tap, version, and digest advance without a repository pin or cooldown. |
| [`securitypedant/octomon`](https://github.com/securitypedant/octomon) | Homebrew formula (rolling; trusted `securitypedant/octomon` tap + `autoUpdate` + `upgrade`) | **Network diagnostics** — when launched, probes network paths and external endpoints, observes interface and per-process traffic, and stores network history and configuration locally. Optional alert flags can send notifications, POST to a webhook, or run a user-supplied command. | The upstream's documented macOS installation uses its dedicated Homebrew tap. The tap and formula advance without a repository pin or cooldown; the tap is trusted so Homebrew can install and upgrade it during rebuilds. |

## firstmate — accept-as-rolling ⚠️

> **Firstmate is an unpinned, continuously trusted third-party supervisor.**
> Tier C also contains the rolling oMLX and Octomon Homebrew entries, but
> Firstmate is treated separately because it orchestrates the agent harnesses.

Only the mini installs Firstmate (`dotfiles.firstmate.enable` in
[`hosts/mini.nix`](hosts/mini.nix)).

[`kunchenguid/firstmate`](https://github.com/kunchenguid/firstmate) is an agent
**distro** — the supervisor that dispatches and manages the crewmate agents doing
work in this repo. Unlike every tool above, it is **not** a pinned flake input or
a pinned npm version:

- On the mini, `scripts/post-switch.sh` **clones** `kunchenguid/firstmate` into
  `~/firstmate` **once**, then deliberately leaves that clone in place on every
  subsequent rebuild (it only verifies the origin remote; it never replaces the checkout).
- The clone contains **mutable configuration and state** and updates itself
  **under firstmate's own update workflow**, on firstmate's own cadence.

The practical consequence: **trust in firstmate is continuous, not a pinned
snapshot.** There is no `flake.lock` line that freezes which firstmate code runs
here. Whatever firstmate's own workflow pulls in becomes what supervises this
machine — and firstmate holds the most reach of anything in the stack, because it
orchestrates the agents that wield the Tier A and Tier B tools. An adopter must
accept that ongoing, rolling trust in the `kunchenguid` account explicitly; the
pinning + cooldown protections above **do not apply to firstmate.**

A rolling Firstmate commit can nevertheless declare a hard dependency floor
above a dotfiles pin. To avoid an availability deadlock without discarding the
cooldown generally,
[`security/firstmate-floor-exceptions.json`](security/firstmate-floor-exceptions.json)
may authorize exactly the lowest released version satisfying that floor. Each
record binds the previous and adopted pins, required floor, expected repository,
and full candidate commit SHA. `scripts/check-firstmate-floor-exceptions.sh`
reads the declaration from that immutable GitHub object, checks release
metadata, rejects unrelated or broader records, and rejects the record once the
ordinary cooldown has elapsed. A spent record is therefore retired, not kept:
each validation run reports the remaining hours and warns inside the last two
days, and `scripts/check-firstmate-floor-exceptions.sh --retire-expired` deletes
every record whose adopted release has completed the cooldown (see `README.md`).
`scripts/check-privileged-tool-releases.sh` therefore rejects every fresh
committed privileged pin unless that evidence is currently valid, including when
the fresh pin happens to equal npm `latest`.

This is an availability exception, not a safety attestation. It deliberately
reduces observation time for one dependency release and does not prove either
the Firstmate commit or package is benign. The cooldown retains independent
value against an npm-publisher/package-only compromise and for every use of the
tool outside Firstmate; integrity, signature, vulnerability, exact-pin, and
review gates remain unchanged.

Why it is nonetheless trusted: it is the intended supervisor for this exact
setup, its clone and origin are checked by `scripts/doctor.sh` on the mini,
and its
state is kept separate from the tracked, pinned portable configuration.

---

## Neovim plugins

This section covers the Neovim upstreams **this repository adds itself**: the
plugin manager and base distribution bootstrapped in
[`home/.config/nvim/lua/config/lazy.lua`](home/.config/nvim/lua/config/lazy.lua),
plus the plugins declared under `home/.config/nvim/lua/plugins/`. LazyVim's own
downstream plugin graph is inherited rather than chosen here and is deliberately
not inventoried individually — that includes plugins LazyVim already ships and
that this repository only reconfigures under `lua/plugins/`, for example
`catppuccin/nvim` and `render-markdown.nvim`.

They are listed by upstream and purpose rather than by revision, because nothing
pins them — see the [disclosed-but-not-pinned stance](#nvim-stance). Naming them
here keeps the explicitly added editor/plugin portion of the direct-upstream
inventory complete.

| Upstream | Where it is declared | Capability granted | Why it is trusted |
|---|---|---|---|
| [`folke/lazy.nvim`](https://github.com/folke/lazy.nvim) | `lua/config/lazy.lua:4` — git-cloned from `--branch=stable` on first launch, then self-managed. | **Plugin manager** — resolves, clones, updates and loads every other Neovim plugin from GitHub, and runs their build steps. The broadest reach of anything in this section: everything below arrives through it. | Widely used, actively maintained plugin manager by folke, who also authors LazyVim. Tracks the `stable` branch rather than the default branch. |
| [`LazyVim/LazyVim`](https://github.com/LazyVim/LazyVim) | `lua/config/lazy.lua:20`, imported as the base spec (`{ "LazyVim/LazyVim", import = "lazyvim.plugins" }`). | **Base distribution** — supplies the options, keymaps, autocmds and plugin graph this configuration builds on, and therefore decides which further upstreams get installed. | Same author as lazy.nvim and the mainstream Neovim starter distribution. Adopted wholesale and deliberately: its inherited plugin graph is the reason the section above scopes individual inventory to what this repository adds on top. |
| [`OXY2DEV/markview.nvim`](https://github.com/OXY2DEV/markview.nvim) | [`home/.config/nvim/lua/plugins/markview-smart-tables.lua`](home/.config/nvim/lua/plugins/markview-smart-tables.lua), as a dependency. It is the Markdown previewer, replacing `render-markdown.nvim`. | Runs Lua inside Neovim to parse open Markdown buffers and draw preview extmarks. It has the same local-process access as any Neovim plugin, but no separate credentials or external service access. | Established, widely used Neovim Markdown renderer, and the required rendering host for smart tables. |
| [`gunasekar/markview-smart-tables.nvim`](https://github.com/gunasekar/markview-smart-tables.nvim) | The same file, as the top-level spec. It is wired into Markview's `renderers.markdown_table` hook, without which it does nothing. | Runs Lua inside Neovim to replace Markview's table renderer with fitted, wrapped virtual text. It operates on open Markdown buffers and window layout only. | Small, narrowly scoped display extension adopted as a trial for one behavior: fitting oversized tables to the window. Its required renderer hook is verifiable with `:checkhealth markview-smart-tables`. |

## Foundational Nix inputs (community infrastructure)

For completeness, the build also depends on standard, widely-used Nix community
inputs, all recorded in `flake.lock`: `nixpkgs` (`nixpkgs-26.05-darwin`),
[`nix-darwin`](https://github.com/nix-darwin/nix-darwin) (`nix-darwin-26.05`),
[`home-manager`](https://github.com/nix-community/home-manager)
(`release-26.05`), and [`nix-homebrew`](https://github.com/zhaofengli/nix-homebrew)
(plus Homebrew's `brew-src`). Rebuilds override the locked `brew-src` with the
latest Homebrew revision; the committed entry remains a fallback for evaluations
without the override. See the
[Homebrew apply behavior](README.md#homebrew-cleanup-warning).
These are the ecosystem's foundational infrastructure —
high-trust, broadly reviewed, and outside the `kunchenguid` concentration that
is this document's concern — but they are named here so those high-level build
trust decisions are not implicit.

[`home.nix`](home.nix) temporarily replaces two nixpkgs packages with newer
upstream releases pinned by hash: a security-patched Go toolchain source for the
treehouse and no-mistakes builds, and mise's official `jdx/mise` macOS release
binary, whose rustls stack reaches TLS 1.3-only servers such as Sigstore's TUF
CDN. Each local comment records when its override can be removed.

---

*Maintaining this file: when a direct upstream in this inventory's scope is
added, removed, or moved between capability tiers, update the matching table
here in the same change. Version pins in the tables are illustrative of the
pinning discipline — the authoritative pins live in [`flake.lock`](flake.lock),
[`agent-tools/package.json`](agent-tools/package.json),
[`firstmate-tools/package.json`](firstmate-tools/package.json), and
[`home.nix`](home.nix) for the temporary Go toolchain and mise pins.
Neovim upstreams have no pin; see the [stance bullet](#nvim-stance).*
