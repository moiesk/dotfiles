{ pkgs, ... }:
# The laptop: the daily desktop. Adds its apps to the shared homebrew.nix lists.
{
  # macOS's ssh is built without USB security key support. These commands run
  # the nixpkgs build by path, so plain `ssh` and git keep using macOS's own.
  environment.systemPackages = [
    (pkgs.writeShellScriptBin "ssh-yubi" ''
      exec ${pkgs.openssh}/bin/ssh "$@"
    '')
    (pkgs.writeShellScriptBin "ssh-yubi-keygen" ''
      exec ${pkgs.openssh}/bin/ssh-keygen "$@"
    '')
  ];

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
      "can1357/tap/omp"
      "securitypedant/octomon/octomon"
    ];

    casks = [
      "nikitabobko/tap/aerospace"
      "anki"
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
