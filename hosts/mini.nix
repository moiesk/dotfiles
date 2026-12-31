{ agentUser, lib, user, ... }:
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

  # ADOPTERS: replace with your own public key(s).
  users.users.${user}.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHCUyQYjOrkZ7fhunYBie4Zr/8b09mI3mhO+VkgeOHlW"
    "sk-ecdsa-sha2-nistp256@openssh.com AAAAInNrLWVjZHNhLXNoYTItbmlzdHAyNTZAb3BlbnNzaC5jb20AAAAIbmlzdHAyNTYAAABBBIdOphd+SL8hsjnrZWKfRlpi0WsnKXEtOoYiilYBj1cAv6GK2y1wAHp5cLDwIoYCgreeY09L1xIinRgv9jSdSOoAAAAEc3NoOg== ssh:"
    "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAIPC455aJkXN7xQSsbctTTCOzjCUI3Gnu6Ubvhrx+67mlAAAABHNzaDo= mini-2"
  ];

  users.users.${agentUser}.home = "/Users/${agentUser}";

  # The agent account's Rex server starts with its app at auto-login. The admin
  # never signs in on screen, so run the admin's server from boot, reachable
  # over the tailnet for restarts and rebuilds away from home.
  #
  # Rex admits every device of the tailnet owner, and the agent account's nodes
  # are among them. Only the tailnet policy keeps them out of this admin shell:
  # it must not let the mini or its agent node start connections. The policy
  # cannot tell accounts apart, so no device that runs agents may reach this one.
  #
  # Changing this service restarts it on the next rebuild and ends its Rex
  # sessions, so run that rebuild over SSH.
  launchd.daemons.rex-admin = {
    # nix-darwin wraps `command` to wait for /nix/store, which restored
    # sessions' shells need.
    command = lib.escapeShellArgs [
      "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"
      "server"
      "run"
      "--tailscale"
      "--tailscale-hostname"
      "mini-${user}-rex"
      "--log-max-size"
      "50MiB"
    ];
    serviceConfig = {
      UserName = user;
      WorkingDirectory = "/Users/${user}";
      EnvironmentVariables.HOME = "/Users/${user}";
      RunAtLoad = true;
      KeepAlive = true;
      # Keep launchd from throttling the shells and builds it hosts.
      ProcessType = "Interactive";
      StandardOutPath = "/Users/${user}/Library/Logs/rex-admin.log";
      StandardErrorPath = "/Users/${user}/Library/Logs/rex-admin.log";
    };
  };

  homebrew.casks = [
    # Claude desktop app, for scheduled tasks.
    "claude"
    # Claude Duet (Anthropic). Not the unrelated `duet` cask (Duet Display).
    "claude-duet"
    # chrome-devtools-axi launches this installed stable Chrome by default.
    "google-chrome"
  ];
}
