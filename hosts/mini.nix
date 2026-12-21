{ agentUser, user, ... }:
# The Mac mini: an always-on agent server reached over Tailscale.
# `user` is the admin. It signs in with SSH keys only and runs rebuild.sh.
# `agentUser` is a standard account (no sudo) that auto-logs in and runs the
# agents. Create both accounts in System Settings before the first rebuild:
# nix-darwin only describes them here, it does not create them.
{
  imports = [ ../modules/headless.nix ];

  headless = {
    enable = true;
    autoLoginUser = agentUser;
  };

  dotfiles.firstmate.enable = true;

  # Without HostName set, `hostname` prints a setup-time default.
  networking.hostName = "mini";
  networking.computerName = "mini";

  # ADOPTERS: replace with your own public key(s). This one is already public
  # at https://github.com/moiesk.keys.
  users.users.${user}.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHCUyQYjOrkZ7fhunYBie4Zr/8b09mI3mhO+VkgeOHlW"
  ];

  users.users.${agentUser}.home = "/Users/${agentUser}";

  homebrew.casks = [
    # Claude desktop app, for scheduled tasks.
    "claude"
    # Claude Duet (Anthropic). Not the unrelated `duet` cask (Duet Display).
    "claude-duet"
    # chrome-devtools-axi launches this installed stable Chrome by default.
    "google-chrome"
  ];
}
