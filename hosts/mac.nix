{ ... }:
# The laptop: the daily desktop. Adds its apps to the shared homebrew.nix lists.
{
  homebrew = {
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
        name = "securitypedant/octomon";
        trusted = true;
      }
    ];

    brews = [
      "herdr"
      "scummvm"
      {
        name = "felixkratz/formulae/borders";
        trusted = true;
      }
      "mole"
      "rust"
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
      "font-fira-code"
      {
        name = "font-fira-mono";
        greedy = false;
      }
      "font-jetbrains-mono"
      "font-jetbrains-mono-nerd-font"
      "gnucash"
      "gpgfrontend"
      "libreoffice"
      "obsidian"
      "porting-kit"
      "qlmarkdown"
      "raycast"
      "suspicious-package"
      "taskexplorer"
      "utm"
      "vlc"
      "zed"
    ];
  };
}
