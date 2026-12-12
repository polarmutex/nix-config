{
  inputs,
  self,
  withSystem,
  ...
}: let
  sources = import ../../../.tack;
  evalConfig = import "${sources.nixpkgs}/nixos/lib/eval-config.nix";
  system = "x86_64-linux";
in {
  flake.nixosConfigurations.polarbear = evalConfig {
    inherit system;
    pkgs = withSystem system ({pkgs, ...}: pkgs);
    modules = [
      {
        _module.args = {
          inherit inputs;
          self' = withSystem system ({self', ...}: self');
        };
      }
      self.nixosModules.host-polarbear
      inputs.sops-nix.nixosModules.sops
      (import sources.nix-maid).nixosModules.default
      inputs.noshell.nixosModules.default
      {
        programs.noshell.enable = true;
      }
    ];
  };

  flake.nixosModules.host-polarbear = {
    pkgs,
    self',
    config,
    inputs,
    ...
  }: {
    nix.settings.cores = 4;
    # 4 jobs x 4 cores = all 16 threads. The default "auto" ran 16 jobs (64
    # threads) and crashed builds; that was the real cause, not the CPU set.
    nix.settings.max-jobs = 4;
    # systemd.services.nix-daemon.serviceConfig.AllowedCPUs = "4-11";

    imports = [
      self.nixosModules.core
      self.nixosModules.doas
      self.nixosModules.nix
      self.nixosModules.openssh
      # inputs.hardware.nixosModules.common-cpu-intel-cpu-only
      # inputs.hardware.nixosModules.common-gpu-nvidia-nonprime
      # inputs.hardware.nixosModules.common-gpu-intel-disable
      # self.nixosModules.nvidia
      self.nixosModules.ai
      self.nixosModules.claude
      self.nixosModules.desktop
      self.nixosModules.bluetooth
      self.nixosModules.fonts
      self.nixosModules.cosmic
      # nixosModules.gnome
      self.nixosModules.graphical
      self.nixosModules.nix
      self.nixosModules.docker
      self.nixosModules.onepassword-service #TODO
      #nixosModules.vmware
      self.nixosModules.yubikey
      self.nixosModules.user-polar
      self.nixosModules.ollama-service
      # self.nixosModules.n8n-service
      self.nixosModules.onepassword
      self.nixosModules.zed
      self.nixosModules.tailscale
      self.nixosModules.claude-desktop
      self.nixosModules.syncthing
      self.wrappers.claude-code-home-assistant.install
    ];

    wrappers.claude-code-polar = {
      enable = true;
      # polarbear-specific wrapper options:
      pluginDirs = [
        "${pkgs.mattpocock-skills}"
        "${pkgs.obsidian-skills}"
        "${pkgs.claude-honcho}"
      ];
      # Honcho on greyhavens. The API key is set with `/honcho setup` and kept
      # in ~/.honcho/config.json, out of the store.
      env.HONCHO_BASE_URL = "https://memory.taile84901.ts.net";
    };

    wrappers.claude-code-home-assistant = {
      enable = true;
    };

    services.claude-desktop.claudeCodePackage = config.wrappers.claude-code-polar.wrapper;

    sops = {
      # This will add secrets.yml to the nix store
      # You can avoid this by adding a string to the full path instead, i.e.
      # sops.defaultSopsFile = "/root/.sops/secrets/example.yaml";
      defaultSopsFile = ./secrets.yaml;
      age = {
        # This will automatically import SSH keys as age keys
        sshKeyPaths = ["/etc/ssh/ssh_host_ed25519_key"];
        # This is using an age key that is expected to already be in the filesystem
        keyFile = "/var/lib/sops-nix/key.txt";
        # This will generate a new key if the key specified above does not exist
        generateKey = true;
      };
      # This is the actual specification of the secrets.
      # sops.secrets.example-key = {};
      # sops.secrets."myservice/my_subdir/my_secret" = {};
      secrets = {
        git_config_work = {
          mode = "440";
          group = "wheel";
        };
        gh-mcp = {
          mode = "440";
          group = "wheel";
        };
        ha-mcp-webhook-url = {
          mode = "440";
          group = "wheel";
        };
        unifi-mcp-env = {
          mode = "440";
          group = "wheel";
        };
        tailscaleAuthKey = {
          mode = "0400";
        };
        syncthingKey = {
          mode = "0400";
          owner = "polar";
        };
      };
    };

    services.tailscale.authKeyFile = config.sops.secrets.tailscaleAuthKey.path;

    # Wake-on-WLAN: let a magic packet (greyhavens' wake-polarbear) wake this
    # host from suspend. Only works from suspend, not poweroff; the Wi-Fi card
    # is unpowered then. 8 = NM_SETTING_WIRELESS_WAKE_ON_WLAN_MAGIC.
    networking.networkmanager.settings.connection."wifi.wake-on-wlan" = 8;

    # greyhavens' sleep-polarbear: its key may only suspend this host, and
    # polkit lets polar suspend from a non-local (SSH) session.
    users.users.polar.openssh.authorizedKeys.keys = [
      ''command="systemctl suspend",restrict ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAaJ66ZeIDx7qUtj5dT6GhwSDyw+qoXv/vruQnJ/Lx+u greyhavens''
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJ6Rnxl/kRa8i/Ekbu80BhJjursrirI9ak+Eidjw4aF5 herdr-mobile"
      # herdr iOS app on the phone
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIE/ZSvEUmYD8nHYz56w2wUlSgYw9+nbTSwm2raKvS09b herdr-mobile"
    ];
    security.polkit.extraConfig = ''
      polkit.addRule(function(action, subject) {
        if ((action.id == "org.freedesktop.login1.suspend" ||
             action.id == "org.freedesktop.login1.suspend-multiple-sessions") &&
            subject.user == "polar") {
          return polkit.Result.YES;
        }
      });
    '';

    # RAM RGB (Corsair Vengeance DDR5): the DIMMs stay powered in S3, so the
    # LEDs keep their last color while suspended. Black them out before sleep
    # and reapply the awake color at boot and after resume. The CLI talks to
    # the openrgb server (auto-connect + --nodetect) so only the server touches
    # SMBus.
    services.hardware.openrgb = {
      enable = true;
      motherboard = "amd";
    };
    # Gigabyte's ACPI claims the SMBus I/O range (\GSA1.SMBI), so i2c_piix4
    # refuses to bind and the RAM is invisible to OpenRGB.
    boot.kernelParams = ["acpi_enforce_resources=lax"];
    systemd.services.rgb-awake = {
      description = "Set RAM RGB color (Columbus Crew yellow)";
      wantedBy = ["openrgb.service" "suspend.target" "hibernate.target" "hybrid-sleep.target" "suspend-then-hibernate.target"];
      after = ["openrgb.service" "suspend.target" "hibernate.target" "hybrid-sleep.target" "suspend-then-hibernate.target"];
      serviceConfig = {
        Type = "oneshot";
        # At boot the server needs a moment to detect devices and listen.
        ExecStartPre = "${pkgs.bash}/bin/bash -c 'for i in $(seq 30); do (echo > /dev/tcp/127.0.0.1/6742) 2>/dev/null && exit 0; sleep 1; done; exit 1'";
        ExecStart = "${pkgs.openrgb}/bin/openrgb --nodetect --device Vengeance --mode direct --color FEDD00";
      };
    };
    systemd.services.rgb-sleep = {
      description = "Turn off RAM RGB before sleep";
      wantedBy = ["sleep.target"];
      before = ["sleep.target"];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${pkgs.openrgb}/bin/openrgb --nodetect --device Vengeance --mode direct --color 000000";
      };
    };

    services.syncthing = {
      cert = "${./syncthing-cert.pem}";
      key = config.sops.secrets.syncthingKey.path;
      settings = {
        devices.greyhavens = {
          id = "2ZSMAQT-VHULN5Y-3Y5JSXX-N2EY5C4-ZGG7RPR-5QHDMUO-XV56GON-TSV55AZ";
          addresses = ["tcp://100.71.153.47:22000"];
        };
        folders."ideaverse-v2" = {
          path = "/home/polar/repos/personal/ideaverse";
          devices = ["greyhavens"];
        };
      };
    };

    # Unlock gnome-keyring when logging in through the cosmic-greeter UI (manual login, not autologin).
    # Autologin goes through greetd's "initial_session", which uses the "greetd" PAM service and already
    # gets enableGnomeKeyring via mkDefault (services.gnome.gnome-keyring.enable = true, set below).
    # Either path needs the "Login" keyring to have an empty password (set once via seahorse) since no
    # password is ever typed for PAM to hand to pam_gnome_keyring.
    security.pam.services.cosmic-greeter.enableGnomeKeyring = true;
    # nix.settings.ssl-cert-file = "/root/work.crt";
    # security.pki.certificates = let
    #   secrets = builtins.trace "secrets:" (builtins.extraBuiltins.readSops ./eval-secrets.nix);
    # in [
    #   secrets.work-cert-1
    #   secrets.work-cert-2
    # ];
    services.displayManager.autoLogin = {
      enable = true;
      user = "polar";
    };
    # https://github.com/NixOS/nixpkgs/issues/103746#issuecomment-945091229
    systemd.services."getty@tty1".enable = false;
    systemd.services."autovt@tty1".enable = false;
    environment.variables.HERMES_MANAGED = "NixOS";

    environment.sessionVariables = {
      # Cpu friendly cargo build jobs
      CARGO_BUILD_JOBS = "10";

      JAVA_HOME = let
        javapkg = pkgs.jdk17.override {enableJavaFX = true;};
      in
        javapkg.home;
      # Increase max memory sizes for gradle builds
      JAVA_OPTIONS = "-Xms1024m -Xmx4096m";
      # https://github.com/swaywm/sway/issues/595
      _JAVA_AWT_WM_NONREPARENTING = "1";
    };

    environment.systemPackages = with pkgs; [
      # Hermes runs on greyhavens. Desktop: add an SSH connection to
      # hermes@greyhavens.taile84901.ts.net. CLI: this wrapper attaches over SSH.
      inputs.hermes-agent.packages.${pkgs.stdenv.hostPlatform.system}.desktop
      (writeShellScriptBin "hermes" ''
        exec ssh -t hermes@greyhavens.taile84901.ts.net hermes $(printf '%q ' "$@")
      '')
      ansible
      unstable.anki-bin
      unstable.devpod
      # unstable.devcontainer  # FIXME: broken build in current nixpkgs-unstable
      flameshot
      unstable.gramps
      unstable.libreoffice
      netscanner
      nix-diff
      unstable.tack
      pkgs.obsidian-polar
      peek
      poppler-utils
      unstable.zoom-us
      neovim
      morgen
      pkgs.git-polar
      ghostty-polar
      google-chrome
      brave
      pkgs.firefox
      nvtopPackages.nvidia
      nodejs
      # ideaverse librarian (aios/skills/librarian.md) and the qmd search it shells out to.
      librarian
      qmd
      uv
      unstable.android-studio
      unstable.vscode
      context7-mcp
      github-mcp
      unstable.nil
      unstable.alejandra
      wl-clipboard
      zizmor
      unstable.defuddle
      unstable.zotero
      kicad
      inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.herdr
      inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.herdr-core
      inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.herdr-app
      inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.codex
      inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.chatgpt
      self'.packages.whisper-dictation-cuda
      self'.packages.whisper-cpp-cuda
    ];

    programs.ydotool.enable = true;
    users.users.polar.extraGroups = ["ydotool"];

    users.users.polar = {
      shell = pkgs.fish-polar;
      maid = {
        imports = [self.maidModules.pi];

        pi.settings.skills = ["/home/polar/repos/personal/ideaverse/aios/skills"];

        # Hourly qmd re-index (BM25 only, no embed) for the librarian's
        # `qmd search -c ideaverse`; the collection was added once by hand.
        systemd.services.qmd-update = {
          description = "Refresh polar's qmd index";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${pkgs.qmd}/bin/qmd update";
            WorkingDirectory = "%h";
          };
        };
        systemd.timers.qmd-update = {
          description = "Hourly qmd re-index";
          wantedBy = ["timers.target"];
          timerConfig.OnCalendar = "*:55";
        };

        file.home = {
          ".gitconfig".source = pkgs.git-polar.gitconfig;
          # Keep syncthing out of the vault's .git directory so it doesn't
          # race with greyhavens's git-based backup sync. Bytecode stays per-host.
          "repos/personal/ideaverse/.stignore".source = pkgs.writeText "ideaverse-stignore" "/.git\n/.obsidian/workspace*.json\n/.obsidian/plugins/snipd-official/data.json\n(?d).DS_Store\n(?d)__pycache__\n";
          "obsidian-headless".source = pkgs.writeShellScript "obsidian-headless" (builtins.readFile ../obsidian-headless.sh);
        };
      };
    };
  };
}
# POP-SHELL
# {
#   lib,
#   pkgs,
#   ...
# }:
# with lib.hm.gvariant; {
#   # Enable extensions
#   dconf.settings = {
#     #
#     # DESKTOP
#     #
#     "org/gnome/desktop/interface" = {
#       color-scheme = "prefer-dark";
#     };
#     "org/gnome/desktop/privacy" = {
#       lock-enabled = false;
#     };
#     "org/gnome/desktop/screensaver" = {
#       lock-enabled = false;
#     };
#     "org/gnome/desktop/session" = {
#       # idle-delay = 900; # 15mins
#     };
#     "org/gnome/desktop/wm/keybindings" = {
#       close = ["<Super>q"];
#       minimize = [];
#       move-to-workspace-1 = ["<Super><Shift>a"];
#       move-to-workspace-2 = ["<Super><Shift>r"];
#       move-to-workspace-3 = ["<Super><Shift>s"];
#       move-to-workspace-4 = ["<Super><Shift>t"];
#       move-to-workspace-5 = ["<Super><Shift>n"];
#       move-to-workspace-6 = ["<Super><Shift>e"];
#       move-to-workspace-7 = ["<Super><Shift>i"];
#       move-to-workspace-8 = ["<Super><Shift>o"];
#       move-to-workspace-9 = [];
#       move-to-workspace-10 = [];
#       switch-to-application-1 = [];
#       switch-to-application-2 = [];
#       switch-to-application-3 = [];
#       switch-to-application-4 = [];
#       switch-to-application-5 = [];
#       switch-to-application-6 = [];
#       switch-to-application-7 = [];
#       switch-to-application-8 = [];
#       switch-to-application-9 = [];
#       switch-to-workspace-1 = ["<Super>a"];
#       switch-to-workspace-2 = ["<Super>r"];
#       switch-to-workspace-3 = ["<Super>s"];
#       switch-to-workspace-4 = ["<Super>t"];
#       switch-to-workspace-5 = ["<Super>n"];
#       switch-to-workspace-6 = ["<Super>e"];
#       switch-to-workspace-7 = ["<Super>i"];
#       switch-to-workspace-8 = ["<Super>o"];
#       switch-to-workspace-9 = [];
#       switch-to-workspace-10 = [];
#     };
#     "org/gnome/desktop/wm/preferences" = {
#       num-workspaces = 8;
#       # button-layout = "appmenu:";
#       # focus-mode = "mouse";
#       # auto-raise = false;
#       # resize-with-right-button = false;
#       workspace-names = [
#         "1"
#         "2"
#         "3"
#         "4"
#         "5"
#         "6"
#         "7"
#         "8"
#       ];
#     };
#     "org/gtk/gtk4/settings/file-chooser" = {
#       show-hidden = true;
#     };
#     "org/gtk/settings/file-chooser" = {
#       date-format = "regular";
#       location-mode = "path-bar";
#       show-hidden = true;
#       show-size-column = true;
#       show-type-column = true;
#       sort-column = "name";
#       sort-directories-first = true;
#       sort-order = "ascending";
#       type-format = "category";
#       view-type = "list";
#     };
#     #
#     # SHELL
#     #
#     "org/gnome/shell" = let
#       extensions = with pkgs.gnomeExtensions; [
#         appindicator
#         auto-move-windows
#         dash-to-dock
#         hide-universal-access
#         pop-shell
#         space-bar
#         user-themes
#       ];
#     in {
#       disable-user-extensions = false;
#       enabled-extensions = map (e: e.extensionUuid) extensions;
#       favorite-apps = [
#         "org.gnome.Nautilus.desktop"
#         "google-chrome.desktop"
#         "code.desktop"
#         "1password.desktop"
#       ];
#     };
#     #
#     # SHELL EXTENSIONS
#     #
#     "org/gnome/shell/extensions/auto-move-windows" = let
#       toWorkspace = w: apps:
#         map (name: "${name}.desktop:${toString w}") apps;
#     in {
#       application-list =
#         # 1. Web (Browsers)
#         (toWorkspace 2 [
#           "brave-browser"
#           "google-chrome"
#           "firefox-devedition"
#         ])
#         ++
#         # 2. Dev (Terminals, editors, ..etc)
#         (toWorkspace 1 [
#           "code"
#           "org.gnome.Console"
#           "org.wezfurlong.wezterm"
#         ])
#         ++
#         # 3. Notes (Obsidian)
#         (toWorkspace 3 [
#           "obsidian"
#         ])
#         ++
#         # 4. Social (Slack, Discord ..etc)
#         (toWorkspace 4 [
#           "discord"
#           "slack"
#         ])
#         ++
#         # 10. Temporarily access (Spotify, 1Password, Settings ..etc)
#         (toWorkspace 8 [
#           "1password"
#           "bluetooth-sendto"
#           "gcm-calibrate"
#           "gcm-picker"
#           "gnome-applications-panel"
#           "gnome-background-panel"
#           "gnome-bluetooth-panel"
#           "gnome-color-panel"
#           "gnome-datetime-panel"
#           "gnome-default-apps-panel"
#           "gnome-diagnostics-panel"
#           "gnome-display-panel"
#           "gnome-firmware-security-panel"
#           "gnome-info-overview-panel"
#           "gnome-keyboard-panel"
#           "gnome-location-panel"
#           "gnome-microphone-panel"
#           "gnome-mouse-panel"
#           "gnome-multitasking-panel"
#           "gnome-network-panel"
#           "gnome-notifications-panel"
#           "gnome-online-accounts-panel"
#           "gnome-power-panel"
#           "gnome-printers-panel"
#           "gnome-region-panel"
#           "gnome-removable-media-panel"
#           "gnome-screen-panel"
#           "gnome-search-panel"
#           "gnome-sharing-panel"
#           "gnome-sound-panel"
#           "gnome-system-monitor-kde"
#           "gnome-thunderbolt-panel"
#           "gnome-universal-access-panel"
#           "gnome-usage-panel"
#           "gnome-user-accounts-panel"
#           "gnome-wacom-panel"
#           "gnome-wifi-panel"
#           "gnome-wwan-panel"
#           "org.gnome.ColorProfileViewer"
#           "org.gnome.Evince-previewer"
#           "org.gnome.Extensions"
#           "org.gnome.Settings"
#           "org.gnome.Shell.Extensions"
#           "org.gnome.tweaks"
#           "spotify"
#         ]);
#     };
#     "org/gnome/shell/extensions/dash-to-dock" = {
#       # Position and size
#       dock-position = "LEFT";
#       dock-fixed = false;
#       dash-max-icon-size = 54;
#       # Launchers
#       show-trash = true;
#       show-mounts = true;
#       # Behavior
#       # scroll-action = "do-nothing";
#       # click-action = "focus-minimize-or-previews";
#       # intellihide-mode = "ALL_WINDOWS";
#       # hot-keys = false;
#       # Appearance
#       # custom-theme-shrink = true;
#       # running-indicator-style = "DOTS";
#       # transparency-mode = "FIXED";
#       # background-opacity = 1.0;
#       # custom-background-color = false;
#       # background-color = "#1e1e2e";
#       # disable-overview-on-startup = true;
#     };
#     "org/gnome/shell/extensions/pop-shell" = {
#       activate-launcher = [];
#       active-hint-border-radius = mkUint32 5;
#       active-hint = true;
#       fullscreen-launcher = false;
#       gap-inner = mkUint32 2;
#       gap-outer = mkUint32 2;
#       mouse-cursor-focus-location = mkUint32 4;
#       mouse-cursor-follows-active-window = false;
#       tile-by-default = true;
#     };
#     "org/gnome/shell/extensions/space-bar/behavior" = {
#       always-show-numbers = false;
#       show-empty-workspaces = true;
#       position = "left";
#       position-index = 0;
#       scroll-wheel = "disabled";
#       smart-workspace-names = false;
#     };
#     "org/gnome/shell/extensions/space-bar/appearance" = {
#       workspaces-bar-padding = mkUint32 12;
#       workspace-margin = mkUint32 4;
#       # active-workspace-text-color = "rgb(0,0,0)";
#       # active-workspace-background-color =
#       #   "rgb(187,160,232)";
#       # inactive-workspace-border-radius = mkUint32 4;
#       # inactive-workspace-font-weight = "700";
#       # inactive-workspace-background-color = "rgba(255,255,255,0.0)";
#       # inactive-workspace-text-color = "rgb(192,191,188)";
#     };
#     "org/gnome/shell/extensions/space-bar/shortcuts" = {
#       enable-activate-workspace-shortcuts = false;
#       enable-move-to-workspace-shortcuts = false;
#       activate-empty-key = [];
#       activate-previous-key = [];
#       open-menu = [];
#     };
#     "org/gnome/shell/extensions/user-theme".name = "Tokyonight-Dark";
#     "org/gnome/mutter" = {
#       edge-tiling = false;
#     };
#   };
#   gtk = {
#     enable = true;
#     theme = {
#       package = pkgs.tokyonight-gtk-theme.override {
#         # macos style window buttons
#         tweakVariants = ["macos"];
#       };
#       name = "Tokyonight-Dark";
#     };
#   };
# }

