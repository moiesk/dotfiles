{ ... }:
{
  homebrew = {
    enable = true;
    enableZshIntegration = true;

    # Homebrew is reserved for native macOS apps, tap-specific tools, and
    # dependencies retained for strict cleanup. Other portable CLI tools live
    # in home.packages instead.
    taps = [
      {
        name = "felixkratz/formulae";
        trusted = true;
      }
      {
        name = "nikitabobko/tap";
        trusted = true;
      }
      {
        name = "basecamp/tap";
        trusted = true;
      }
      {
        name = "can1357/tap";
        trusted = true;
      }
      {
        name = "jundot/omlx";
        clone_target = "https://github.com/jundot/omlx.git";
        trusted = true;
      }
      {
        name = "securitypedant/octomon";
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
      "herdr"
      "scummvm"
      {
        name = "felixkratz/formulae/borders";
        trusted = true;
      }
      "mole"
      "rust"
      "jundot/omlx/omlx"
      "can1357/tap/omp"
      "securitypedant/octomon/octomon"
    ];

    casks = [
      "nikitabobko/tap/aerospace"
      "anki"
      # Antigravity CLI, Google's terminal coding agent. The cask installs `agy`
      # with its self-updater disabled so Homebrew owns upgrades.
      "antigravity-cli"
      "basecamp/tap/basecamp-cli"
      "claude-code"
      "codex"
      "font-fira-code"
      {
        name = "font-fira-mono";
        greedy = false;
      }
      "font-jetbrains-mono"
      "font-jetbrains-mono-nerd-font"
      "ghostty"
      "gnucash"
      "gpgfrontend"
      # Grok Build, xAI's terminal coding agent. The cask installs two
      # binaries, `grok` and `agent`; the generic `agent` name is upstream's.
      "grok-build"
      "libreoffice"
      "obsidian"
      "porting-kit"
      "qlmarkdown"
      "raycast"
      # Rex, the daily terminal; rex.nix tracks its settings. The cask also
      # links the `rex` CLI into Homebrew's bin. Rex updates itself through
      # Sparkle, so Homebrew stays off its upgrades: a cask upgrade runs the
      # cask's uninstall steps, which `launchctl remove` the Rex server
      # (com.superlogical.rex.server.*) and so end every live Rex session,
      # including one running the rebuild. greedy = false keeps `brew bundle`
      # from upgrading this auto-updating cask under greedyCasks.
      # A hand-installed /Applications/Rex.app must be adopted once before the
      # first rebuild: brew install --cask --adopt rex-app
      {
        name = "rex-app";
        greedy = false;
      }
      "suspicious-package"
      # Tailscale's standalone macOS app; it ships its own `tailscale` CLI, so
      # the CLI-only `tailscale` formula is deliberately not declared.
      "tailscale-app"
      "taskexplorer"
      "utm"
      "vlc"
      "zed"
    ];

    # Always converge casks to Homebrew's latest available version, including
    # self-updating and unversioned apps that normal upgrades may skip.
    greedyCasks = true;

    onActivation = {
      # scripts/update-homebrew.sh refreshes brew-src, taps, and API data first;
      # `brew update` cannot work against nix-homebrew's store-backed brew.
      autoUpdate = false;
      upgrade = true;
      cleanup = "zap";
      extraEnv = {
        HOMEBREW_NO_ANALYTICS = "1";
        HOMEBREW_NO_ENV_HINTS = "1";
      };
    };
  };
}
