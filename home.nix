{ config, dotfilesDir, inputs, osConfig, pkgs, user, ... }:
let
  dotfiles = dotfilesDir;
  link = path: config.lib.file.mkOutOfStoreSymlink "${dotfiles}/home/${path}";
  firstmate = osConfig.dotfiles.firstmate.enable;
  # `project` names the locked npm tree under ~/.local/share that
  # scripts/post-switch.sh installs.
  npmHelper = project: name: package: entrypoint: pkgs.writeShellScriptBin name ''
    exec ${mise}/bin/mise exec -- node \
      "$HOME/.local/share/${project}/node_modules/${package}/${entrypoint}" \
      "$@"
  '';
  agentHelper = npmHelper "agent-tools";
  firstmateHelper = npmHelper "firstmate-tools";
  piWrapper = pkgs.writeShellScriptBin "pi" ''
    exec ${mise}/bin/mise exec -- \
      "$HOME/.local/share/agent-tools/node_modules/.bin/pi" \
      "$@"
  '';
  # agy ignores $SHELL and runs agent commands with the first `zsh` on PATH,
  # which is Home Manager's. Putting this link first makes it run macOS's /bin/zsh.
  agyDefaultShell = pkgs.runCommand "agy-default-shell" { } ''
    mkdir -p "$out/bin"
    ln -s /bin/zsh "$out/bin/zsh"
  '';
  # Activation runs this reviewed script from the store, not from the mutable
  # working tree. shellcheck runs at build time; jq/coreutils come from the store.
  materializeAgentConfigsApp = pkgs.writeShellApplication {
    name = "materialize-agent-configs";
    runtimeInputs = [ pkgs.jq pkgs.coreutils ];
    text = builtins.readFile ./scripts/materialize-agent-configs.sh;
  };
  # Go 1.26.12 includes fixes for GO-2026-6809 (crypto/x509), GO-2026-6859
  # (net/http), and GO-2026-7037 (standard library; fixed in 1.26.12). The
  # followed nixpkgs-26.05-darwin channel still ships an older Go. Only
  # treehouse and no-mistakes use this override; return to pkgs.buildGoModule
  # and the upstream treehouse package when the channel carries Go >= 1.26.12.
  go_1_26_12 = pkgs.go_1_26.overrideAttrs (_: {
    version = "1.26.12";
    src = pkgs.fetchurl {
      url = "https://go.dev/dl/go1.26.12.src.tar.gz";
      hash = "sha256-e6hJwtfQxIXHm+RGcKNpMQbmwWrbNz2NUPkvW9EAPAE=";
    };
  });
  buildGoModuleGo1_26_12 = pkgs.buildGoModule.override { go = go_1_26_12; };
  # mise before 2026.12.2 used Secure Transport on macOS, which stops at TLS 1.2,
  # while Sigstore's TUF CDN now requires TLS 1.3, so every GitHub-attestation
  # check failed (jdx/mise#16409, fixed by #16410). The followed channel ships
  # 2026.5.12, and newer mise sources need a newer rustc than the channel has,
  # so this installs upstream's release binary, which uses rustls, pinned by
  # hash. It links only macOS system libraries. Return to pkgs.mise when the
  # channel carries mise >= 2026.12.2.
  mise = pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
    pname = "mise";
    version = "2026.12.7";
    src = pkgs.fetchurl {
      url = "https://github.com/jdx/mise/releases/download/v${finalAttrs.version}/mise-v${finalAttrs.version}-macos-arm64.tar.gz";
      hash = "sha256-fL0FWCgu8hRgFEteDxKksv3PK8hrlY3YH38qIebbaow=";
    };
    nativeBuildInputs = [ pkgs.installShellFiles ];
    installPhase = ''
      runHook preInstall
      install -Dm755 bin/mise $out/bin/mise
      installManPage man/man1/mise.1
      installShellCompletion --cmd mise \
        --bash <(HOME=$TMPDIR $out/bin/mise completion bash) \
        --fish <(HOME=$TMPDIR $out/bin/mise completion fish) \
        --zsh <(HOME=$TMPDIR $out/bin/mise completion zsh)
      # Updates come from this pin, not `mise self-update`.
      mkdir -p $out/lib/mise
      touch $out/lib/mise/.disable-self-update
      runHook postInstall
    '';
    meta = {
      homepage = "https://mise.jdx.dev";
      license = pkgs.lib.licenses.mit;
      mainProgram = "mise";
      platforms = [ "aarch64-darwin" ];
      sourceProvenance = [ pkgs.lib.sourceTypes.binaryNativeCode ];
    };
  });
  upstreamTreehouse = inputs.treehouse.packages.${pkgs.stdenv.hostPlatform.system}.default;
  treehouse = buildGoModuleGo1_26_12 {
    inherit (upstreamTreehouse) pname version src vendorHash;
    # buildGoModule appends -buildid= itself and warns when it is passed in.
    ldflags = pkgs.lib.remove "-buildid=" upstreamTreehouse.ldflags;
    # Mirror the upstream package's check setup; mkDerivation does not expose
    # these as attrs. Upstream disables checks because its e2e tests need
    # network and filesystem access the Nix sandbox does not provide.
    nativeCheckInputs = [ pkgs.git pkgs.python3 ];
    doCheck = false;
  };
  noMistakesVersion = "1.106.1";
  noMistakes = buildGoModuleGo1_26_12 {
    pname = "no-mistakes";
    version = noMistakesVersion;
    src = inputs.no-mistakes;
    vendorHash = "sha256-maAVBptEtdrGanJHwAPAmuGBorzIMUgK6T+NmIz1kS0=";
    subPackages = [ "cmd/no-mistakes" ];
    ldflags = [
      "-s"
      "-w"
      "-X github.com/kunchenguid/no-mistakes/internal/buildinfo.Version=v${noMistakesVersion}"
    ];
  };
  mattSkillGroups = [ "engineering" "productivity" "misc" ];
  mattSkillPathsForGroup = group:
    let
      groupRoot = "${inputs.matt-pocock-skills}/skills/${group}";
      entries = builtins.readDir groupRoot;
      skillNames = builtins.filter (name:
        entries.${name} == "directory" &&
        builtins.pathExists "${groupRoot}/${name}/SKILL.md"
      ) (builtins.attrNames entries);
    in
    map (name: "${group}/${name}") skillNames;
  mattSkillPaths = pkgs.lib.concatMap mattSkillPathsForGroup mattSkillGroups;
  packageSkill = name: source: {
    inherit name source;
  };
  renamedPackageSkill = name: declaredName: source: packageSkill name (pkgs.runCommand "${name}-skill" { } ''
    mkdir -p "$out"
    cp -R ${source}/. "$out"
    substituteInPlace "$out/SKILL.md" \
      --replace-fail "name: ${declaredName}" "name: ${name}"
  '');
  managedSkills = map (path: {
    name = builtins.baseNameOf path;
    source = "${inputs.matt-pocock-skills}/skills/${path}";
  }) mattSkillPaths ++ [
    (packageSkill "chrome-devtools-axi" "${inputs.chrome-devtools-axi}/skills/chrome-devtools-axi")
    (packageSkill "gh-axi" "${inputs.gh-axi}/skills/gh-axi")
    (renamedPackageSkill "lavish-axi" "lavish" "${inputs.lavish-axi}/skills/lavish")
  ] ++ pkgs.lib.optionals firstmate [
    (packageSkill "quota-axi" "${inputs.quota-axi}/skills/quota-axi")
    (packageSkill "tasks-axi" "${inputs.tasks-axi}/skills/tasks-axi")
  ];
  canonicalSkillFiles = builtins.listToAttrs (map (skill: {
    name = ".agents/skills/${skill.name}";
    value.source = skill.source;
  }) managedSkills);
  harnessSkillFiles = builtins.listToAttrs (pkgs.lib.concatMap (skill: map (prefix: {
    name = "${prefix}/${skill.name}";
    value.source = config.lib.file.mkOutOfStoreSymlink
      "${config.home.homeDirectory}/.agents/skills/${skill.name}";
  }) [ ".claude/skills" ".pi/agent/skills" ]) managedSkills);
in
{
  imports = [ ./rex.nix ];

  home.username = user;
  home.homeDirectory = "/Users/${user}";
  home.stateVersion = "24.11";

  # Home Manager 26.05 currently generates its manpage through an options.json
  # derivation that drops Nix store-path context and warns on every rebuild.
  manual.manpages.enable = false;

  # ADOPTERS: these are the repo owner's preferred macOS defaults. They are
  # intentionally not copied from the reference dotfiles repository; adjust them
  # to taste.
  #
  # They live here, not in nix-darwin's system.defaults, because nix-darwin
  # writes user defaults for system.primaryUser only; the mini's agent account,
  # which holds that machine's screen session, would never get them.
  targets.darwin.defaults = {
    "com.apple.dock".autohide = true;
    NSGlobalDomain.AppleInterfaceStyleSwitchesAutomatically = true;
    "com.apple.finder" = {
      ShowTabView = true;
      FinderSpawnTab = true;
      AppleWindowTabbingMode = "always";
    };
  };

  # The Dock reads its settings only at launch. nix-darwin restarted the admin's
  # Dock after every activation while it owned these settings; keep that for the
  # admin. Other accounts, such as the agent account holding the mini's screen,
  # pick up a Dock change at their next sign-in.
  home.activation.restartDock = pkgs.lib.mkIf (user == osConfig.system.primaryUser)
    (config.lib.dag.entryAfter [ "setDarwinDefaults" ] ''
      run /usr/bin/killall -q Dock || true
    '');

  home.packages = with pkgs; [
    android-tools
    btop
    bun
    colima
    docker-client
    doctl
    eza
    fd
    ffmpeg
    fx
    fzf
    gh
    gitleaks
    gnupg
    go
    httpie
    jq
    jujutsu
    lazydocker
    lazygit
    lazyjj
    llmfit
    macmon
    markdownlint-cli2
    neovim
    noMistakes
    p7zip
    pinentry_mac
    ripgrep
    shellcheck
    silver-searcher
    smartmontools
    starship
    tabiew
    tmux
    uv
    wget
    piWrapper
    (agentHelper "gh-axi" "gh-axi" "dist/bin/gh-axi.js")
    (agentHelper "chrome-devtools-axi" "chrome-devtools-axi" "dist/bin/chrome-devtools-axi.js")
    (agentHelper "lavish-axi" "lavish-axi" "dist/cli.mjs")
  ] ++ pkgs.lib.optionals firstmate [
    treehouse
    (firstmateHelper "quota-axi" "quota-axi" "dist/bin/quota-axi.js")
    (firstmateHelper "tasks-axi" "tasks-axi" "dist/bin/tasks-axi.js")
  ];

  home.sessionVariables = {
    EDITOR = "nvim";
    SUDO_EDITOR = "nvim";
    GDRIVE_CREDS_DIR = "$HOME/.config/mcp-gdrive";
    BUN_INSTALL = "$HOME/.bun";
    LAVISH_AXI_HOST = "127.0.0.1";
    # Nix owns the binary; self-update cannot replace a store path.
    NO_MISTAKES_NO_UPDATE_CHECK = "1";
  };

  home.sessionPath = [
    "$HOME/.local/bin"
    "$HOME/.bun/bin"
  ];

  programs.zsh = {
    enable = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;
    # /etc/zshrc puts Homebrew's site-functions on every account's fpath, and
    # compaudit flags directories owned by another non-root user, so an account
    # that does not own the Homebrew prefix would be prompted on every shell.
    # It already runs binaries from that prefix, so trusting its completions
    # adds nothing; the Homebrew owner keeps the normal audit.
    completionInit = ''
      # Official Codex and Grok completions, written per account by
      # scripts/install-agent-clis.sh. Must precede compinit.
      fpath=("${config.home.homeDirectory}/.local/share/zsh/site-functions" $fpath)
      autoload -U compinit
      if [[ -e /opt/homebrew/share/zsh && ! -O /opt/homebrew/share/zsh ]]; then
        compinit -u
      else
        compinit
      fi
    '';
    history = {
      path = "${config.home.homeDirectory}/.history";
      size = 10000;
      save = 50000;
    };
    initContent = ''
      # Shells started with FM_AGENT_SHELL redirect later history writes to a
      # separate file. The marker must be present before zsh starts so typed
      # launch commands use that file too.
      if [[ -n ''${FM_AGENT_SHELL-} ]]; then
        HISTFILE="${config.home.homeDirectory}/.history-agents"
      fi

      # A shell that only runs a command (zsh -i -c ..., such as the no-mistakes
      # daemon's login-shell probe) never reaches a prompt, so mise's per-directory
      # hook would freeze the PATH it computed at startup into every child process.
      # Shims resolve the version from each command's own directory instead.
      if [[ -n ''${ZSH_EXECUTION_STRING-} ]]; then
        eval "$(${config.programs.mise.package}/bin/mise activate zsh --shims)"
      else
        eval "$(${config.programs.mise.package}/bin/mise activate zsh)"
      fi

      eval "$(starship init zsh)"

      if command -v fzf >/dev/null 2>&1; then
        source <(fzf --zsh)
      fi

      autoload -U up-line-or-beginning-search
      autoload -U down-line-or-beginning-search
      zle -N up-line-or-beginning-search
      zle -N down-line-or-beginning-search
      bindkey "^[[A" up-line-or-beginning-search
      bindkey "^[[B" down-line-or-beginning-search

      export GPG_TTY=$(tty)

      [ -s "$HOME/.bun/_bun" ] && source "$HOME/.bun/_bun"

      agy() { PATH="${agyDefaultShell}/bin:$PATH" command agy "$@"; }

      # The official Codex installer owns ~/.local/bin/codex, so the laptop's
      # theme wrapper cannot stay a file there. It is moved to
      # codex.dotfiles-backup on the first install.
      codex() {
        local theme="catppuccin-latte"
        if [[ "$(defaults read -g AppleInterfaceStyle 2>/dev/null)" == "Dark" ]]; then
          theme="catppuccin-mocha"
        fi
        "$HOME/.local/bin/codex" -c "tui.theme=\"''${theme}\"" "$@"
      }
    '';
  };

  # mise owns the pinned language runtimes and activates them in new shells.
  programs.mise = {
    enable = true;
    package = mise;
    # Activated by programs.zsh.initContent, which picks shims for non-prompt shells.
    enableZshIntegration = false;
    globalConfig = {
      settings = {
        ruby.compile = false;
        # Projects pin Ruby and Python in .ruby-version and .python-version,
        # which mise reads without trusting the folder (unlike a project mise.toml).
        idiomatic_version_file_enable_tools = [ "ruby" "python" ];
      };
      tools = {
        node = "24.20.0";
        ruby = "4.0.6";
      };
    };
  };

  programs.git = {
    enable = true;
    lfs.enable = true;
    # Repository build output belongs in each project's own .gitignore.
    ignores = [
      ".DS_Store"
      "*.sw[nop]"
      ".idea/"
      ".bundle/"
      ".byebug_history"
      ".env"
      "/tags"
      "rerun.txt"
      "**/.beads/"
      "**/.claude/settings.local.json"
    ];
    settings = {
      init.defaultBranch = "main";
      push.default = "current";
      color.ui = "auto";
      alias = {
        aa = "add --all";
        ap = "add --patch";
        branches = "for-each-ref --sort=-committerdate --format=\"%(color:blue)%(authordate:relative)%09%(color:red)%(authorname)%09%(color:white)%(color:bold)%(refname:short)\" refs/remotes";
        ci = "commit -v";
        co = "checkout";
        pf = "push --force-with-lease";
        st = "status";
        br = "branch";
        type = "cat-file -t";
        dump = "cat-file -p";
        alias = "config --get-regexp ^alias\\.";
        hist = "log --pretty=format:\"%h %ad | %s%d [%an]\" --graph --date=short";
        ls = "log -n 16 --pretty=format:\"%C(yellow)%h %C(cyan)[%cn] %C(reset)%s %C(red)%d\" --decorate";
        ll = "log -n 6 --pretty=format:\"%C(yellow)%h %C(cyan)[%cn] %C(reset)%s %C(red)%ad\" --decorate --date=short --stat";
        tree = "log -n 16 --pretty=format:\"%C(yellow)%h %C(cyan)[%cn] %C(reset)%s %C(red)%d\" --decorate --graph";
        assume = "update-index --assume-unchanged";
        unassume = "update-index --no-assume-unchanged";
        assumed = "!git ls-files -v | grep '^h' | cut -c 3-";
      };
      core.autocrlf = "input";
      merge.ff = "only";
      fetch.prune = true;
      rebase.autosquash = true;
      diff.colorMoved = "zebra";
      # HTTPS to GitHub authenticates with gh's token. This file is a read-only
      # store link, so `gh auth setup-git` cannot write it. The leading "" drops
      # inherited helpers (the system osxkeychain, locked over SSH) for these
      # hosts only; other hosts and SSH remotes are unaffected. This mirrors
      # programs.gh.gitCredentialHelper without letting programs.gh take over
      # gh's own mutable config.yml.
      credential = builtins.listToAttrs (map
        (host: {
          name = host;
          value.helper = [ "" "${pkgs.gh}/bin/gh auth git-credential" ];
        })
        [ "https://github.com" "https://gist.github.com" ]);
      # ADOPTERS: change these to your own name and email before rebuilding, so
      # you do not author commits under the repo owner's identity. Unlike the
      # flake `user`, bootstrap.sh does not rewrite these automatically.
      # useConfigOnly = true keeps Git from falling back to a guessed
      # user.name/user.email, so a blank here fails loudly rather than silently
      # committing under the wrong identity.
      user = {
        name = "Moises Eskinazi";
        email = "moiesk@gmail.com";
        useConfigOnly = true;
      };
    };
  };

  home.file = {
    ".config/nvim".source = link ".config/nvim";

    ".config/ghostty/themes/Catppuccin Latte Herdr".source = link ".config/ghostty/themes/Catppuccin Latte Herdr";
    "Library/Application Support/com.mitchellh.ghostty/config".source = link "Library/Application Support/com.mitchellh.ghostty/config";

    ".config/herdr/config.toml".source = link ".config/herdr/config.toml";

    # Herdr desktop app themes. Link files, not the directory: the app writes
    # its own shipped themes (atom-one-dark, win98) into themes/.
    ".config/herdr-app/themes/catppuccin-mocha.json".source = link ".config/herdr-app/themes/catppuccin-mocha.json";
    ".config/herdr-app/themes/catppuccin-macchiato.json".source = link ".config/herdr-app/themes/catppuccin-macchiato.json";
    ".config/herdr-app/themes/catppuccin-frappe.json".source = link ".config/herdr-app/themes/catppuccin-frappe.json";
    ".config/herdr-app/themes/catppuccin-latte.json".source = link ".config/herdr-app/themes/catppuccin-latte.json";

    ".claude/hooks/statusline.js".source = link ".claude/hooks/statusline.js";

    ".markdownlint-cli2.jsonc".source = link ".markdownlint-cli2.jsonc";
  } // canonicalSkillFiles // harnessSkillFiles;

  # Harnesses write selections and state back to their user configuration.
  # Materialize ordinary files after the old Home Manager links are removed,
  # preserving existing local keys while reapplying tracked portable defaults.
  #
  # Activation-time code runs from the store (reviewed, immutable); runtime
  # data/config stays out-of-store in ~/.dotfiles. Do not "simplify" this back
  # to running the script straight from the mutable working tree.
  home.activation.materializeAgentConfigs =
    config.lib.dag.entryAfter [ "linkGeneration" ] ''
      ${materializeAgentConfigsApp}/bin/materialize-agent-configs "${dotfiles}"
    '';
}
