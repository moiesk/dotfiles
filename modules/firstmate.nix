{ lib, ... }:
# Gates everything that only Firstmate uses: its clone, treehouse, and the
# tools in firstmate-tools/. home.nix and the post-switch and doctor scripts
# all read this one switch.
{
  options.dotfiles.firstmate.enable = lib.mkEnableOption "Firstmate and the tools only it uses";
}
