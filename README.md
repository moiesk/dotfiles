# dotfiles

My repeatable Apple Silicon Mac setup for agentic development. It is inspired
by [kunchenguid/dotfiles](https://github.com/kunchenguid/dotfiles), but the
configuration and macOS preferences here are derived from my own machine.

One repository manages:

- Codex, Claude Code, Grok Build, Antigravity CLI, OMP, and Pi with shared
  tools and portable settings
- Ghostty, Herdr, zsh, Starship, fzf, mise, and Neovim/LazyVim
- Portable CLI tools with Nix, plus native and tap-specific tools with Homebrew
- no-mistakes and Lavish
- Firstmate, Treehouse, `quota-axi`, and `tasks-axi` on the mini only
- Dock auto-hide, automatic light/dark appearance, and Finder tabs

## Fresh Mac

Prerequisites:

- Apple Silicon Mac running macOS 15 (Sequoia) or newer
- macOS administrator access
- Git and internet access

Clone and bootstrap:

```sh
git clone https://github.com/moiesk/dotfiles.git
cd dotfiles
./bootstrap.sh
```

`bootstrap.sh`:

1. Installs Determinate Nix if needed.
2. Selects the host and links the checkout to `~/.dotfiles`.
3. Checks the configured username and offers to update it.
4. Evaluates the locked flake without applying it.
5. Replaces any installed Claude Code, Codex and Grok casks, and on the laptop the Antigravity CLI cask, with official copies, then shows Homebrew items that strict cleanup would remove.
6. Applies the first nix-darwin/Home Manager build.
7. Installs user-scoped agent tools, including official Claude Code, Codex and Grok for this account (and Antigravity CLI on the laptop), and runs the doctor.

Open a new terminal after it finishes. Applications still require their normal
interactive sign-ins; credentials and sessions are deliberately not stored
here.

## Homebrew cleanup warning

`homebrew.onActivation.cleanup = "zap"` is intentional. On every rebuild,
Homebrew removes formulae, casks, and taps that are not declared in
`homebrew.nix`. For casks, zap can also remove associated application files.
Claude Code, Codex, Grok and Antigravity CLI are an exception:
`scripts/retire-harness-casks.sh` uninstalls those casks without `--zap` before
the preview, so cleanup cannot delete `~/.claude.json` or
`~/.gemini/antigravity-cli`. Each account first gets official copies of Claude
Code, Codex and Grok, and on the laptop of Antigravity CLI. The mini has no
Antigravity CLI, so there a stray cask is only removed.

The first bootstrap is guarded: it prints the undeclared delta and requires the
exact confirmation phrase `WIPE UNDECLARED`. Stop there and edit
`homebrew.nix` (or `hosts/<host>.nix`) if the preview contains anything you want to keep.

`./rebuild.sh` runs the same preview before every switch and stops for the
`WIPE UNDECLARED` confirmation when it finds undeclared items. Add new packages
to `homebrew.nix` (or `hosts/<host>.nix`) before rebuilding. Pass `--yes` (or set `REBUILD_YES=1`) to
skip the preview once the declared state is already correct; without an opt-out
and without an interactive terminal the rebuild refuses to zap rather than doing
it silently.

Rebuilds first resolve Homebrew's latest source revision and refresh package
metadata, then build and switch against that revision with
`--override-input brew-src` and greedily upgrade declared casks except Rex.
Using the latest Homebrew interpreter prevents new formula or cask DSL methods
from breaking activation before an upgrade can run. The override is not written
to `flake.lock`, so rebuilds do not change the lock file; the rebuild output
prints the selected
revision instead. The committed `brew-src` lock entry is only a stale fallback
for evaluations without the override, such as `nix flake check`. This
intentionally favors the latest available release, including for
self-updating or unversioned apps such as agent harnesses. Rex updates itself
through Sparkle.
The final doctor check fails if any Homebrew formula or cask other than Rex is
still outdated, or if Homebrew cannot load its package data to tell, as from
the mini's `agent` account, which cannot write the admin's Homebrew lock folder.
Claude Code, Codex and Grok Build, and on the laptop Antigravity CLI, are
installed per account from their official installers by
`scripts/post-switch.sh`. Each copy updates itself, and every rebuild runs that
update too. `scripts/retire-harness-casks.sh` removes the old casks without `--zap` before Homebrew cleanup, including
when `--yes` skips the preview, so dropping them cannot delete
`~/.claude.json` or `~/.gemini/antigravity-cli`. `scripts/validate.sh` fails if
a host declares any of the four from Homebrew again. Other casks, and formula
harnesses such as OMP, still upgrade through Homebrew. Pi
(`@earendil-works/pi-coding-agent`) is installed from its latest npm release
on every rebuild by `scripts/post-switch.sh`, with the doctor confirming it
is present. The
[first-party harness policy](TRUST.md)
and third-party trust decisions, including oMLX's rolling Tier C exception and the pinned
`kunchenguid` tools, are documented in `TRUST.md`.

## Daily use

Edit the repository in place, then apply:

```sh
./rebuild.sh
```

Validate without changing the machine:

```sh
./scripts/validate.sh
nix flake check --no-build
```

Check the live result:

```sh
./scripts/doctor.sh
```

Git uses `gh` credentials for HTTPS access to `github.com` and
`gist.github.com`. Sign in with `gh auth login` before pushing over HTTPS;
SSH remotes keep their usual authentication.

## Package ownership

Portable command-line tools are normally declared in `home.packages` and pinned
by the flake lock. Homebrew owns macOS app bundles, fonts, native tools, and
tools whose chosen distribution is a dedicated tap. OMP is intentionally a
rolling first-party harness formula; oMLX and Octomon are distributed from
their own taps. Claude Code, Codex, Grok Build and Antigravity CLI are not
Homebrew casks and not Nix packages: each account gets its own copy from the
vendor installer, installed by `scripts/install-agent-clis.sh` (Antigravity CLI
on the laptop only). The Homebrew list otherwise contains
direct installs; `rust` is the one retained build dependency because oMLX needs
it and the strict preflight treats installed build-only leaves as undeclared
unless they are explicit.

Remove tap-backed packages in two rebuilds: first remove the formula or cask
while leaving its tap declared, then remove the now-unused tap in the following
rebuild. Homebrew cannot uninstall a package after its defining tap is gone.

## mise runtimes

Home Manager enables mise, pins Node 24.24.0 and Ruby 4.1.0, and activates mise
in new Zsh sessions. Interactive shells use mise's directory hook; command-only
Zsh shells use mise's shims so child commands resolve installed runtimes from
their own working directory. Mise reads project `.ruby-version` and
`.python-version` files without requiring directory trust. Runtime installation
is serialized and retried once because parallel first-run GPG key imports can
race. Ruby uses mise's precompiled Apple Silicon binaries, falling back to a
source build when no binary is available. There is no global Python pin. To use
a project's `.python-version`, run `mise install` in that project; then mise
resolves its Python version, including through its shim in command-only shells.
Until then, the default Python applies, as it does outside those projects.
Homebrew provides the native `vips` library used by Rails applications with the
`ruby-vips` gem.

After a rebuild, `scripts/post-switch.sh` restarts the no-mistakes daemon to
refresh its PATH. If pipeline runs are active, the restart is skipped; run
`no-mistakes daemon restart` when they finish. An account with no GUI login
session (the mini's admin over SSH) skips the restart: on the mini the daemon
runs as the `agent` account, whose own `post-switch.sh` run, which `rebuild.sh`
starts in that account's login session, restarts it.

After rebuilding, open a new shell and run:

```sh
mise current
mise exec -- node --version
mise exec -- ruby --version
./scripts/doctor.sh
```

Advance the other pinned Nix inputs by naming each one. A blanket `nix flake
update` also drags `nixpkgs`, `nix-darwin`, and `home-manager` along, which
turns a single reviewable pin bump into an untargeted framework upgrade
(Homebrew itself advances automatically on every `./rebuild.sh`):

```sh
nix flake update treehouse no-mistakes   # name only the inputs you intend to move
./scripts/validate.sh
./rebuild.sh
```

For the `*-axi` tools, the flake input is only one of three pins that must move
together; see `AGENTS.md` for the full bump procedure.

## Zsh history

Interactive Zsh sessions use `~/.history`. Sessions started with a nonempty
`FM_AGENT_SHELL` write to `~/.history-agents` instead. On the mini,
Firstmate's current Rex worker launch does not set this marker before Zsh
starts, so its typed launch commands still enter `~/.history`.

## Hosts

`flake.nix` defines one system per machine: `mac` (the laptop) and `mini`
(an always-on agent server). Scripts read the host from `/etc/dotfiles-host`,
which every switch writes. Before the first switch, `rebuild.sh` defaults to
`mac`, but `bootstrap.sh` asks for the host, or stops when it has no terminal
to ask on. Set `DOTFILES_HOST` to override, for example on the mini's first run:

```sh
DOTFILES_HOST=mini ./bootstrap.sh
```

The mini declares both its system hostname and computer name as `mini`.

Only the mini runs Firstmate. `hosts/mini.nix` sets
`dotfiles.firstmate.enable`, which installs Treehouse, `quota-axi`, `tasks-axi`,
and their skills, has `scripts/post-switch.sh` clone Firstmate and install
`firstmate-tools/`, and has `scripts/doctor.sh` check them. The switch is off
everywhere else.

The mini needs, before that first run:

1. An admin account (`moiesk`) and a standard account (`agent`), both made in
   System Settings, with a home folder for `agent` (sign in as it once).
   nix-darwin does not create them; `bootstrap.sh` and `rebuild.sh` stop
   before switching when `agent` or its home folder is missing.
2. FileVault off, and Users & Groups > Automatically log in as `agent`.
3. This repository cloned at `/Users/Shared/dotfiles` by the admin. The agent
   account reads it but cannot change it. `rebuild.sh` refuses to run from any
   other path on the mini.
4. oMLX installed once by hand. On its first install only, the
   `jundot/omlx/omlx` formula (0.8.7) asks an interactive y/N question,
   "install without custom kernels?". Bootstrap cannot answer it: the prompt
   cancels after 30 seconds and the Homebrew step fails. This applies to the
   first bootstrap on any new host, since every host declares oMLX. Answer it
   ahead of time:

   ```sh
   echo y | brew install jundot/omlx/omlx
   ```

   To build oMLX with its custom kernels instead, install full Xcode, then run:

   ```sh
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   xcodebuild -downloadComponent MetalToolchain
   brew reinstall jundot/omlx/omlx --with-custom-kernel
   ```

   Xcode and the custom kernels stay out of the declared configuration on
   purpose: Homebrew formulas install before App Store apps, so a declared
   Xcode would not be there yet when the formula builds.

`modules/headless.nix` turns on key-only SSH, never-sleep, restart after
power loss, and wake for network access. Only the admin can sign in over SSH
(`AllowUsers`), so the `agent` account cannot grant itself an SSH login.
After the admin's `scripts/post-switch.sh`, `rebuild.sh` runs it again as every
other account Home Manager configures, here the `agent` account, so that account
gets its own agent tools and runtimes. `bootstrap.sh` installs only the admin's;
run `./rebuild.sh` once after it.

`hosts/mini.nix` also runs a Rex server for the admin from boot, on the tailnet
as `mini-moiesk-rex`. Its first start needs a Tailscale sign-in, whose link is
in `~/Library/Logs/rex-admin.log`. Rex admits every device of the tailnet owner,
including the `agent` account's, so the tailnet policy must stop the mini's
agent nodes from starting connections. The policy tells devices apart, not
accounts, so any program on a device that may reach this server can open the
admin shell: keep devices that run agents from reaching it. Turn off key expiry
for this node in the Tailscale admin console, or it signs out when the key
expires while `scripts/doctor.sh` still passes. Rebuild over SSH, not from this
Rex, when the service itself changes: the switch restarts it and ends its
sessions.

## Repository map

| Path | Purpose |
| --- | --- |
| `flake.nix` / `flake.lock` | Pinned nix-darwin, Home Manager, nix-homebrew, and nixpkgs inputs |
| `configuration.nix` | Platform, user, and system-wide settings |
| `homebrew.nix` | Homebrew packages every host gets, and the strict convergence policy |
| `hosts/*.nix` | Per-machine settings and Homebrew packages (`mac`, `mini`) |
| `modules/headless.nix` | Always-on server settings used by the mini |
| `home.nix` | Shell, Git, environment variables, the three requested macOS behaviors for every account, and out-of-store symlinks |
| `modules/firstmate.nix` | The switch for Firstmate and the tools only it uses |
| `agent-tools/`, `firstmate-tools/` | Locked npm tools for every host, and for Firstmate hosts only |
| `AGENTS.md` / `CLAUDE.md` | Project-local instructions (`CLAUDE.md` imports `AGENTS.md`) |
| `home/.*` | Portable app configurations copied from the working Mac |
| `bootstrap.sh` | One-time fresh-machine setup |
| `rebuild.sh` | Normal apply workflow |
| `scripts/homebrew-preflight.sh` | Destructive cleanup preview for bootstrap and rebuild |
| `scripts/update-homebrew.sh` | Replaces `brew update` for bootstrap and rebuild: resolves the latest brew-src revision for `--override-input`, then refreshes taps and formula/cask data |
| `scripts/post-switch.sh` | Pinned agents/tools, official agent CLIs, plus mise runtime installation |
| `scripts/install-agent-clis.sh` | Per-account official Claude Code, Codex and Grok install or update, plus Antigravity CLI on the laptop |
| `scripts/retire-harness-casks.sh` | Removes those Homebrew casks without `--zap` after installing the host's official copies; on the mini, a stray Antigravity CLI cask is only removed |
| `scripts/nix-gc.sh` | Interval-gated Nix garbage collection after a successful switch |
| `scripts/doctor.sh` | Read-only outcome checks, plus server checks on the mini |
| `scripts/host.sh` | Prints this machine's flake host |
| `scripts/homebrew-bin.sh` | Prints the brew whose packages activation cleans up |
| `scripts/check-secrets.sh` | Repository credential guard |

## Agent instructions

The root `AGENTS.md` and the `CLAUDE.md` import pointing at it contain
instructions for this project only. Home Manager deliberately does not install
them into any agent's top-level configuration directory.

If global instructions are added later, keep each source in its explicit path
under `home/` (for example, `home/.codex/AGENTS.md`) and link that file from
`home.nix`. Do not reuse the project instruction file as global configuration.

`gh-axi`, `chrome-devtools-axi`, and `lavish-axi` are exact-pinned in
`agent-tools/package.json`, and Firstmate's `quota-axi` and `tasks-axi` in
`firstmate-tools/package.json`, each with its complete dependency tree and
registry integrity hashes committed in the `package-lock.json` beside it.
`scripts/post-switch.sh` installs those reviewed trees with `npm ci` (the second
only on the mini), then installs
Pi (`@earendil-works/pi-coding-agent`) at its latest release on top: Pi is a
deliberately rolling first-party harness (no pin, no cooldown — see `TRUST.md`),
so it is intentionally absent from `package.json`/`package-lock.json`.
`scripts/use-installed-pi-libraries.sh` then makes the `pi` command load Pi's
libraries from that tree instead of the copies bundled inside Pi; if it cannot,
the rebuild warns, finishes and fails its closing doctor check. The
npm-audit and registry-signature gates then cover every installed tree, Pi
included. A production vulnerability that cannot yet be cleared by the
reviewed pins must have a documented, expiring entry in
`security/npm-audit-exceptions.json`; the audit gate fails again when that
exception expires. The privileged `gh-axi`, `chrome-devtools-axi`, and
`quota-axi` pins additionally carry the same release-cooldown hold as Treehouse
and no-mistakes below: the daily CI gate holds a newer npm release through the
cooldown, then fails until the pin is deliberately advanced. That gate also
fails on a committed privileged pin that is itself still inside the cooldown
unless a valid Firstmate dependency-floor exception covers it (see `TRUST.md`
and the preflight below).

The Pi, `lavish-axi`, and `quota-axi` transitive security overrides, and
`quota-axi`'s accepted output-contract and execution boundaries, are documented
in `TRUST.md`.

Nix-managed wrappers invoke the exact mise-pinned Node runtime directly, so
they do not depend on an agent session's inherited shell initialization or Node
shim state.
Dependabot checks daily and proposes minor and patch updates as soon as their
cooldown expires, while security updates bypass the delay and target the minimum
patched version. Major routine
updates remain manual. A Dependabot proposal for an `*-axi` tool moves only the
npm pin, so CI marks it red on purpose; it is replaced by a coordinated update
rather than merged (see `AGENTS.md`).

Treehouse and no-mistakes use the equivalent Go/Nix policy. Their release tags,
source revisions, and NAR hashes are pinned through `flake.lock`. Daily CI scans
the exact locked source commits with pinned `govulncheck`, compiles and smoke
tests both commands using a current Go security patch, and reports a newer
stable release only after a seven-day cooldown. The installed commands also use
a security-patched Go toolchain; see [the build-source disclosure](TRUST.md#foundational-nix-inputs-community-infrastructure).
Go findings, including
module-only findings outside a reachable call path, fail unless they have a
scoped, expiring entry in `security/go-vulnerability-exceptions.json`.

Every installable skill bundled with the pinned npm agent tools is pinned as a
flake input, exposed from `~/.agents/skills`, and linked into Claude and Pi.
The package skills use their npm package names: `chrome-devtools-axi`, `gh-axi`,
`lavish-axi`, and, on the mini only, `quota-axi` and `tasks-axi`. Pi's
example-only dynamic-resources skill is deliberately excluded.

Firstmate is different: it is an agent distro whose clone contains mutable
configuration and state. Only the mini installs it. Bootstrap there creates
`~/firstmate` once, then leaves that
clone under Firstmate's own update workflow instead of replacing it on every
rebuild. Per-project setup remains explicit: run `no-mistakes init` to add a
validation gate.

### Firstmate dependency-floor preflight

Use this separate two-step workflow when a reviewed candidate Firstmate commit
raises a hard tool floor above the committed dotfiles pin. Never substitute a
branch name or mutable `origin/main` for the full candidate SHA:

```sh
candidate=f1a4af426d7199c1781bc91ccd143b8e1f732d10
./scripts/check-firstmate-floor-exceptions.sh --candidate "$candidate"
./scripts/update-agent-tool-pin.sh --firstmate-commit "$candidate" <tool> <version>
git diff --check
./scripts/validate.sh
```

The first command reports every declared floor and exits nonzero while any pin
is unmet. The updater records the narrow exception and coordinates the reviewed
Nix, npm, lockfile, and trust surfaces; its own validation owns the detailed
record checks. Review and ship that dotfiles change first. The captain then
checks out the reviewed branch on the mini and runs:

```sh
./rebuild.sh
```

Only after that succeeds, update Firstmate separately on the mini (normally
through its `/updatefirstmate` workflow). Its guarded mechanical command is:

```sh
"$HOME/firstmate/bin/fm-update.sh"
```

Rebuild installs only committed pins and deliberately neither inspects, fetches,
nor modifies the existing mutable `~/firstmate` clone.

#### Retiring an exception

An exception is only valid while its adopted release is still inside the
seven-day cooldown; once the cooldown elapses the record is stale evidence and
`scripts/check-firstmate-floor-exceptions.sh` rejects it, which also fails the
daily privileged-tool security run. Every validation run prints how many hours
remain (`retire in 42h`) and warns on stderr inside the last two days, so the
deadline is visible before it bites. Retire the expired record mechanically and
ship the removal:

```sh
./scripts/check-firstmate-floor-exceptions.sh --retire-expired
git diff security/firstmate-floor-exceptions.json
./scripts/validate.sh
```

The command deletes only records whose adopted release has completed the
ordinary cooldown — those pins now stand on the normal policy and need no
exception — and leaves the pins themselves untouched.

`scripts/doctor.sh` verifies commands, skills, and, on the mini, the Firstmate
clone. Its
Grok Bot tripwire fails if the monitored message, Mac Mail send, egress tunnel,
WebAuthn proxy, or always-allowed local-tool settings turn on, or if the local
computer-use or overlay gate turns on. The Mac Mail gate file is not checked: it
mirrors a vendor feature flag, not a user switch. Absent gate files pass;
malformed or unreadable files fail. This checks switches, not effective
permissions.

Tool-specific portable preferences remain separate from mutable harness state:

- Codex: `/etc/codex/config.toml` supplies the tracked personality, enabled
  plugins, desktop preferences, and feature flags. The higher-precedence
  `~/.codex/config.toml` is an ordinary machine-local file for model, effort,
  and project trust choices.
- Claude: `home/.claude/settings.portable.json` tracks the status line, theme,
  TUI, plugins, marketplaces, and `autoUpdatesChannel` (`latest`). Home Manager overlays those
  keys onto the ordinary `~/.claude/settings.json`, preserving machine-local
  model, effort, and other harness-written keys. With current Claude Code
  payloads, the status line shows context usage against the auto-compact point,
  matching `/context`; its token window appears once usage reaches 10%.
- Pi: `settings.json` and `models.json` are entirely machine-local because the
  current contents select a local provider, model catalog, and thinking level.
- Grok Build: nothing is tracked. The harness keeps its own configuration,
  credentials, and state under `~/.grok`, and this repository neither links nor
  materializes any of it.
- Antigravity CLI: `home/.gemini/antigravity-cli/settings.portable.json` tracks
  `read_file` sandbox rules for the Nix store, Nix profile, and Homebrew paths
  so that sandboxed commands can execute from them. It also tracks rules for
  mise's shims, installs, config (`~/.config/mise`), and state
  (`~/.local/state/mise`), which the shims need to resolve and run tools such
  as `node`. Version files inside the agy workspace still apply, but ones
  outside it, such as `~/.tool-versions`, stay unreadable, so the global
  `~/.config/mise` pins win there. Home Manager adds those rules to the ordinary
  `~/.gemini/antigravity-cli/settings.json`, keeping agy's trusted workspaces
  and saved permission rules. agy only accepts absolute paths, so tracked
  `read_file(~/...)` rules are expanded to `$HOME` during that merge. Without
  these rules, sandboxed commands from those paths fail with `Operation not
  permitted`. The zsh `agy` function puts a `zsh` link to macOS's `/bin/zsh`
  first on `PATH`, because agy runs commands with the first `zsh` there rather
  than `$SHELL`.
  Updater state stays local, and the Google sign-in stays in the macOS Keychain.

`scripts/materialize-agent-configs.sh` performs the migration after Home
Manager removes legacy links. It accepts missing files, so first bootstrap does
not require Claude, Codex, Antigravity, or Pi to have run. An existing regular
file is preserved, and an existing readable managed symlink is converted to a
regular file before its local values are merged.

Generated state is not tracked: model and effort selections, local provider
catalogs, auth files, histories, transcripts, caches, logs, sockets, jobs,
project trust lists, installation IDs, and local app bundle paths.

## Editing linked configs

Home Manager uses out-of-store symlinks for most app configuration. Editing
Neovim, Ghostty, or Herdr's TUI config through their normal paths edits this
checkout directly. The Herdr desktop app's four Catppuccin themes (Mocha for
dark, Latte for light, plus Macchiato and Frappé) are linked individually from
`home/.config/herdr-app/themes/`, leaving room for the app's shipped themes.
Theme selection stays in the app's untracked
`~/.config/herdr-app/layouts/.state`; change it through the app.

Rex keeps its settings in macOS user defaults rather than a file, so
`rex.nix` writes them with `defaults` on every rebuild: appearance, layout,
server options, and the Catppuccin Mocha/Latte custom themes stored in
`home/rex/custom-themes.json`. Tracked values win over changes made in Rex's
Settings window, so record a setting in `rex.nix` to keep it. Remote Control,
the automatic-update preferences, window frames, paired sync hosts, and other
per-machine state stay untracked live app state. The web client is
deliberately disabled as far as Rex allows: the allowed web-client origins are
tracked as an empty list, so no custom origin can connect, but Rex 1.0 always
allows its own hosted client (`https://rex.superlogical.com`) and has no
setting to turn that off. Rex itself is installed by the `rex-app` Homebrew
cask and keeps updating itself through Sparkle; rebuilds do not upgrade it.
A copy installed by hand from the DMG is adopted by Homebrew Bundle on the first
rebuild. To adopt it ahead of time, run:

```sh
brew install --cask --adopt rex-app
```

Homebrew accepts a Sparkle-updated Rex even if its build differs from the cask
artifact because the cask declares `auto_updates true`. If adoption fails for
another reason and the existing app must be replaced, switch to a different
terminal app, quit Rex, then run `brew install --cask --force rex-app` there.
Quitting Rex ends its live sessions. The replacement does not zap its macOS
defaults settings; Sparkle can update the cask-installed app afterwards.

The rebuild replaces Rex's custom theme list wholesale, so a theme created in
Rex's UI is deleted unless you export it first. To re-export the themes into
this checkout, run:

```sh
defaults export com.superlogical.rex - | python3 -c 'import plistlib,sys,json;print(json.dumps(json.loads(plistlib.loads(sys.stdin.buffer.read())["Workspace.customThemes"]),indent=2,sort_keys=True))' > home/rex/custom-themes.json
```

For agent harnesses, edit portable Claude, Codex, and Antigravity defaults in
this checkout, while model, effort, project trust, and Pi settings remain local
under the harness's normal home-directory paths. Run `./rebuild.sh` to apply
portable-default or Nix changes.

## Nix garbage collection

`./rebuild.sh` reclaims Nix store space through `scripts/nix-gc.sh` after a
switch succeeds, so cleanup rides along with the rebuild you already run instead
of a scheduled job a powered-off laptop would silently miss. The behavior:

- **At most once every 7 days.** The last successful cleanup is timestamped in
  `${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/nix-gc-last-run` (outside this
  repository); a rebuild within the interval skips collection.
- **Keeps a 30-day rollback window.** Collection uses
  `nix-collect-garbage --delete-older-than 30d` for both the user and the
  root-owned system profile, so every generation from the last 30 days —
  including the current one — survives and the rollback commands below keep
  working. It never uses a bare `-d`, which would delete every older generation.
- **Deduplicates the store.** `nix store optimise` runs afterward (best-effort).
- **Skippable.** Set `REBUILD_SKIP_GC=1` to skip collection for a single
  rebuild.

The interval, the 30-day retention window, and the skip variable are named
constants at the top of `scripts/nix-gc.sh`. To collect manually at any time:

```sh
nix-collect-garbage --delete-older-than 30d       # user generations
sudo nix-collect-garbage --delete-older-than 30d  # system generations
```

## Rollback and recovery

List nix-darwin generations:

```sh
darwin-rebuild --list-generations
```

Roll back to the previous system generation:

```sh
sudo darwin-rebuild --rollback
```

Switch to a specific known-good generation from the list above:

```sh
sudo darwin-rebuild --switch-generation <N>
```

If the shell or login itself is broken and `darwin-rebuild` will not run,
activate a known-good generation directly from its system profile link:

```sh
sudo /nix/var/nix/profiles/system-<N>-link/bin/switch-to-configuration switch
```

`./rebuild.sh` builds the system closure (`darwin-rebuild build`) before it
switches, so a configuration that fails to evaluate or build aborts without
touching the running system. The rollback commands above recover when a switch
that did activate turns out to be broken.

Home Manager uses the suffix `.dotfiles-backup` when an existing file blocks
the first activation. Review those backups after a successful migration and
remove them manually when no longer needed.

The original fork and its Git history were intentionally detached and replaced
when this standalone repository was created.
