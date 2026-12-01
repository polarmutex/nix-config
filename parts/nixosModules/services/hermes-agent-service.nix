{ inputs, ... }: {
  flake.nixosModules.hermes-agent-service = {
    config,
    lib,
    ...
  }: let
    cfg = config.services.hermes-agent-service;
  in {
    imports = [inputs.hermes-agent.nixosModules.default];

    options.services.hermes-agent-service = {
      enable = lib.mkEnableOption "Hermes Agent gateway service";

      model = lib.mkOption {
        type = lib.types.str;
        default = "anthropic/claude-sonnet-4-20250514";
        description = "Default model (OpenRouter format or native provider ID).";
      };

      secretsFile = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        example = "config.sops.secrets.hermes-env.path";
        description = ''
          Path to an env file containing API keys, e.g.:
            OPENROUTER_API_KEY=sk-or-...
            ANTHROPIC_API_KEY=sk-ant-...
          Use sops-nix or agenix to manage this file.
        '';
      };

      hostUsers = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [];
        description = "Users to receive a ~/.hermes symlink to the shared service state (container mode only).";
      };

      containerEnable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Run inside a persistent Ubuntu container (allows apt/pip/npm installs).
          Default is native mode: a hardened systemd unit with only Nix-provided tools.
          Upstream refuses container mode together with backendMode != "none".
        '';
      };

      containerBackend = lib.mkOption {
        type = lib.types.enum ["docker" "podman"];
        default = "docker";
        description = "Container runtime when containerEnable is set. Podman runs rootful (needs passwordless sudo for podman).";
      };

      backendMode = lib.mkOption {
        type = lib.types.enum ["none" "serve" "dashboard"];
        default = "none";
        description = ''
          Extra backend process run alongside the gateway: "serve" (headless, for
          Desktop/WebSocket clients) or "dashboard" (adds the browser panel).
          Binds services.hermes-agent.backend.host:port (default 127.0.0.1:9119);
          non-loopback binds require auth.
        '';
      };

      workingDirectory = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Agent working directory (visible to the agent as its workspace).";
      };

      extraDependencyGroups = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [];
        description = "pyproject.toml optional extras to include (e.g. [ \"messaging\" ] for Telegram/Discord/Slack).";
      };
    };

    config = lib.mkIf cfg.enable {
      services.hermes-agent = {
        enable = true;
        addToSystemPackages = true;

        settings.model.default = cfg.model;

        environmentFiles = lib.optional (cfg.secretsFile != null) cfg.secretsFile;

        extraDependencyGroups = cfg.extraDependencyGroups;

        workingDirectory = lib.mkIf (cfg.workingDirectory != null) cfg.workingDirectory;

        backend.mode = cfg.backendMode;

        container = lib.mkIf cfg.containerEnable {
          enable = true;
          backend = cfg.containerBackend;
          hostUsers = cfg.hostUsers;
        };
      };
    };
  };
}
