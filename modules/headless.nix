{ config, lib, ... }:

# Keeps a Mac with no screen or person in front of it reachable and awake.
# Ported from kunchenguid/headless (modules/darwin/headless.nix), with these
# differences:
#   - Spotlight stays on: this machine is also driven over Screen Sharing.
#   - The Nix Apps step stays enabled: first setup happens at a desk, where
#     App Management can be granted.
#   - Tailscale is the GUI app from homebrew.nix, so there is no daemon option.
#   - Auto-login is for a separate non-admin account, not the admin.
let
  cfg = config.headless;
  inherit (lib) mkOption types;
in
{
  options.headless = {
    enable = lib.mkEnableOption "the always-on, SSH-reachable machine settings";

    autoLoginUser = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = ''
        Account signed in on the machine's screen at every start, so GUI apps
        and per-user servers run unattended. Needs FileVault off. macOS stores
        the password in /etc/kcpassword when you pick this account under
        System Settings > Users & Groups > Automatically log in as; nix-darwin
        cannot write that file.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.users.users.${config.system.primaryUser}.openssh.authorizedKeys.keys != [ ];
        message = "headless turns SSH passwords off; give the admin at least one key in users.users.<admin>.openssh.authorizedKeys.keys.";
      }
      {
        assertion = cfg.autoLoginUser != config.system.primaryUser;
        message = "headless.autoLoginUser must not be the admin account.";
      }
    ];

    # SSH is the way in. Drop sessions whose other end has gone after about
    # three minutes, so they never fill the connection limit.
    services.openssh.enable = true;
    services.openssh.extraConfig = ''
      ClientAliveInterval 60
      ClientAliveCountMax 3
    '';

    # sshd keeps the first value it reads, and macOS ships 100-macos.conf, so
    # this drop-in is named to load first.
    #
    # Only the admin may sign in, and only with the keys declared here, which
    # nix-darwin serves through AuthorizedKeysCommand (101-authorized-keys.conf;
    # the first assertion above guarantees there is one). AuthorizedKeysFile
    # none stops sshd reading ~/.ssh/authorized_keys, so no account, the agent
    # included, can grant itself a login by writing a key there.
    environment.etc."ssh/sshd_config.d/000-headless.conf".text = ''
      PasswordAuthentication no
      KbdInteractiveAuthentication no
      PermitRootLogin no
      AllowUsers ${config.system.primaryUser}
      AuthorizedKeysFile none
    '';

    system.defaults.loginwindow.autoLoginUser = cfg.autoLoginUser;

    # Only the display may sleep; nobody is looking at it.
    power.sleep = {
      computer = "never";
      harddisk = "never";
      display = 10;
    };

    system.activationScripts.postActivation.text = ''
      # pmset only accepts settings this Mac has; `pmset -g cap` lists them.
      headless_has() { /usr/bin/pmset -g cap | /usr/bin/grep -qw "$1"; }
      for headless_setting in "autorestart 1" "womp 1" "powernap 0"; do
        headless_name="''${headless_setting%% *}"
        if headless_has "$headless_name"; then
          # shellcheck disable=SC2086 # name and value are two arguments.
          /usr/bin/pmset -a $headless_setting
        else
          echo >&2 "headless: warning: this Mac has no $headless_name power setting"
        fi
      done
    '' + lib.optionalString (cfg.autoLoginUser != null) ''
      [ -e /etc/kcpassword ] \
        || echo >&2 "headless: warning: auto-login has no stored password; pick ${cfg.autoLoginUser} under Users & Groups > Automatically log in as"
      [ "$(/usr/bin/fdesetup isactive 2>/dev/null || true)" != true ] \
        || echo >&2 "headless: warning: FileVault is on, so auto-login cannot work"
    '';
  };
}
