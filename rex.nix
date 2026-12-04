# Rex (com.superlogical.rex) keeps its settings in macOS user defaults, not in
# a config file, so they are applied with `defaults` on every activation.
# Tracked values win: change a setting here (or re-export it from the app)
# rather than only in Rex's Settings window, or the next rebuild reverts it.
#
# Deliberately untracked, because they are per-machine or app state: window
# frames, last focused session, program activity, RexSync.servers (paired
# hosts), the cached local-server route, onboarding/migration flags, the
# launch keyboard layout, and Sparkle's update bookkeeping.
{ config, ... }:
let
  domain = "com.superlogical.rex";
  # Rex stores custom themes as a JSON array inside a <data> value, which
  # lib.generators.toPlist (and so targets.darwin.defaults) cannot express.
  # The ids are referenced by Workspace.darkThemeID / lightThemeID below.
  customThemes = ./home/rex/custom-themes.json;
in
{
  targets.darwin.defaults.${domain} = {
    "Workspace.appearance" = "system";
    "Workspace.interfaceStyle" = "blendTheme";
    "Workspace.darkThemeID" = "custom-CCAEFB4B-F30A-42E9-B933-9961F29D9B5D"; # catppuccin-mocha
    "Workspace.lightThemeID" = "custom-7B98E364-D5B1-4DAE-A738-0C74F82EBCEF"; # catppuccin-latte
    "Workspace.activityGrouping" = "priority";
    "Workspace.sidebarCollapsed" = false;
    "Workspace.sidebarPosition" = "right";
    "Workspace.tabBarEdge" = "top";
    "Workspace.tabIconTintMode" = "off";
    "Workspace.tabStyle" = "horizontal";

    "rex.agents.names-sessions" = false;
    "rex.client.remoteControl" = true;
    "rex.server.automatic-restart-enabled" = true;
    "rex.server.block-plugin-reload-enabled" = false;
    "rex.server.run-mode" = "bundled";
    "rex.server.web-client-origin-patterns" = [ "https://rex.superlogical.com" ];

    SUAutomaticallyUpdate = true;
    SUEnableAutomaticChecks = true;
  };

  # Runs after targets.darwin.defaults' own import step. The theme file is
  # read from the store, so activation never depends on the mutable checkout.
  home.activation.rexCustomThemes =
    config.lib.dag.entryAfter [ "setDarwinDefaults" ] ''
      run /usr/bin/defaults write ${domain} Workspace.customThemes \
        -data "$(/usr/bin/xxd -p ${customThemes} | /usr/bin/tr -d '\n')"
    '';
}
