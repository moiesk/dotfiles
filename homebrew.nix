{ ... }:
{
  homebrew = {
    enable = true;
    enableZshIntegration = true;

    # Homebrew is reserved for native macOS apps, tap-specific tools, and
    # dependencies retained for strict cleanup. Other portable CLI tools live
    # in home.packages instead.
    # Every host gets the lists below. Host-only packages live in
    # hosts/<name>.nix and merge into these lists. Cleanup is "zap", so a
    # package a host does not declare is removed from that host.
    taps = [
      {
        name = "jundot/omlx";
        clone_target = "https://github.com/jundot/omlx.git";
        trusted = true;
      }
    ];

    brews = [
      # Runtime dependencies for mise's precompiled Ruby binaries.
      "gmp"
      "libyaml"
      "openssl@3"
      "readline"
      # Native image processing for Rails applications using ruby-vips.
      "vips"
      # End of Runtime dependencies for mise' precompiled Ruby binaries
      "jundot/omlx/omlx"
      # Build dependency: jundot/omlx/omlx, plus libimagequant and librsvg under
      # vips, build from source with rust. Declared so zap does not list it as
      # undeclared on hosts where it is installed only for those builds.
      "rust"
    ];

    casks = [
      "claude-code"
      "codex"
      "ghostty"
      # Grok Build, xAI's terminal coding agent. The cask installs two
      # binaries, `grok` and `agent`; the generic `agent` name is upstream's.
      "grok-build"
      # Rex, the daily terminal; rex.nix tracks its settings. The cask also
      # links the `rex` CLI into Homebrew's bin. Rex updates itself through
      # Sparkle, so Homebrew stays off its upgrades: a cask upgrade runs the
      # cask's uninstall steps, which `launchctl remove` the Rex server
      # (com.superlogical.rex.server.*) and so end every live Rex session,
      # including one running the rebuild. The activation bundle does not
      # upgrade installed casks; post-switch skips Rex when upgrading others.
      # See README.md for adopting an existing hand-installed app.
      {
        name = "rex-app";
        greedy = false;
      }
      # Tailscale's standalone macOS app; it ships its own `tailscale` CLI, so
      # the CLI-only `tailscale` formula is deliberately not declared.
      "tailscale-app"
    ];

    # Converge casks other than Rex to Homebrew's latest available version.
    greedyCasks = true;

    onActivation = {
      # scripts/update-homebrew.sh selects the latest brew-src and refreshes taps
      # and API data first;
      # `brew update` cannot work against nix-homebrew's store-backed brew.
      autoUpdate = false;
      upgrade = false;
      cleanup = "zap";
      extraEnv = {
        HOMEBREW_NO_ANALYTICS = "1";
        HOMEBREW_NO_ENV_HINTS = "1";
        HOMEBREW_NO_INSTALL_UPGRADE = "1";
      };
    };
  };
}
