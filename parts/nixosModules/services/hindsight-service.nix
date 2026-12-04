{inputs, ...}: {
  # Hindsight agent memory server (https://hindsight.vectorize.io). The slim
  # build bundles no local models, so the LLM, embeddings and reranker are all
  # remote; which ones is per host (services.hindsight.environment).
  flake.nixosModules.hindsight-service = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.services.hindsight;

    # Ahead of nixpkgs (1.2.1). Drop once unstable catches up.
    package = pkgs.unstable.hindsight-api-slim.overridePythonAttrs (old: rec {
      version = "1.3.1";
      src = pkgs.fetchFromGitHub {
        owner = "vectorize-io";
        repo = "hindsight";
        tag = "v${version}";
        hash = "sha256-8sRDvbhM2fR+OVvSm8r4EQoRcfEubZNUMAEXiXzWcaQ=";
      };
      # text2date (1.3's default recall date parser) isn't in nixpkgs; the
      # service uses the dateparser analyzer instead.
      pythonRemoveDeps = old.pythonRemoveDeps ++ ["text2date"];
      # Wants >= 1.109; nixpkgs has 1.108.
      pythonRelaxDeps = old.pythonRelaxDeps ++ ["litellm"];
      # The local-onnx extra, for in-process embeddings (provider "onnx"); the
      # model is fetched from Hugging Face into $HOME/.cache on first start.
      dependencies =
        old.dependencies
        ++ (with pkgs.unstable.python3Packages; [onnxruntime transformers tokenizers huggingface-hub]);
    });

    # The web UI, from llm-agents (1.1.0) moved to the API's version.
    controlPlane = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.hindsight-control-plane.overrideAttrs (old: let
      inherit (package) version src;
      # 1.3 ships its fonts locally, so drop llm-agents' font patch and the
      # postPatch step installing them; keep its package-lock fixes.
      patches = [];
      postPatch = lib.concatStringsSep "\n\n" (lib.filter (p: !lib.hasPrefix "fonts=" p) (lib.splitString "\n\n" old.postPatch));
    in {
      inherit version src patches postPatch;
      npmDeps = old.npmDeps.overrideAttrs {
        inherit src patches postPatch;
        name = "hindsight-control-plane-${version}-npm-deps";
        outputHash = "sha256-Jx+FMzR+Q/v2AjLvC6+bm4z4utZKQHO5yfMZ2s9YDTQ=";
      };
    });
  in {
    options.services.hindsight = {
      port = lib.mkOption {
        type = lib.types.port;
        default = 8888;
      };
      controlPlanePort = lib.mkOption {
        type = lib.types.port;
        default = 9999;
      };
      environment = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = {};
        description = "Extra HINDSIGHT_API_* settings (non-secret).";
      };
      environmentFile = lib.mkOption {
        type = lib.types.path;
        description = ''
          Systemd EnvironmentFile with the API keys, shared with the control
          plane: HINDSIGHT_API_TENANT_API_KEY is also its key for the API, and
          HINDSIGHT_CP_ACCESS_KEY (optional) gates its login page.
        '';
      };
    };

    config = {
      services.postgresql = {
        extensions = ps: [ps.pgvector];
        ensureDatabases = ["hindsight"];
        ensureUsers = [
          {
            name = "hindsight";
            ensureDBOwnership = true;
          }
        ];
      };
      # Hindsight's migrations skip extensions that already exist, so create
      # them as the superuser rather than needing them trusted for its role.
      systemd.services.postgresql-setup.postStart = ''
        psql -d hindsight -c 'CREATE EXTENSION IF NOT EXISTS vector; CREATE EXTENSION IF NOT EXISTS pg_trgm; CREATE EXTENSION IF NOT EXISTS btree_gin;'
      '';

      # A static user (not DynamicUser) so credentials logged in under its
      # state dir, e.g. a Codex auth.json, keep a stable owner.
      users.users.hindsight = {
        isSystemUser = true;
        group = "hindsight";
        home = "/var/lib/hindsight";
      };
      users.groups.hindsight = {};

      systemd.services.hindsight = {
        description = "Hindsight agent memory server";
        wantedBy = ["multi-user.target"];
        # postgresql.target includes postgresql-setup (ensureUsers/Databases).
        after = ["postgresql.target" "network-online.target"];
        requires = ["postgresql.target"];
        wants = ["network-online.target"];
        environment =
          {
            HINDSIGHT_API_HOST = "127.0.0.1";
            HINDSIGHT_API_PORT = toString cfg.port;
            # Peer auth over the Unix socket as the `hindsight` user.
            HINDSIGHT_API_DATABASE_URL = "postgresql://hindsight@/hindsight?host=/run/postgresql";
            HOME = "/var/lib/hindsight";
            HINDSIGHT_API_QUERY_ANALYZER = "dateparser";
          }
          // cfg.environment;
        serviceConfig = {
          ExecStart = lib.getExe package;
          EnvironmentFile = cfg.environmentFile;
          User = "hindsight";
          Group = "hindsight";
          StateDirectory = "hindsight";
          Restart = "on-failure";
          RestartSec = 10;
        };
      };

      # hindsight-admin (reembed, backup, ...) as the service user with the
      # service's environment and secrets.
      environment.systemPackages = [
        (pkgs.writeShellScriptBin "hindsight-admin" ''
          if [ -t 0 ]; then io=--pty; else io=--pipe; fi
          exec sudo systemd-run --quiet --wait --collect "$io" --uid=hindsight --gid=hindsight \
            -p EnvironmentFile=${cfg.environmentFile} \
            ${lib.concatStringsSep " " (lib.mapAttrsToList (n: v: lib.escapeShellArg "--setenv=${n}=${v}") config.systemd.services.hindsight.environment)} \
            ${lib.getExe' package "hindsight-admin"} "$@"
        '')
      ];

      systemd.services.hindsight-control-plane = {
        description = "Hindsight control plane (web UI)";
        wantedBy = ["multi-user.target"];
        after = ["hindsight.service"];
        wants = ["hindsight.service"];
        environment = {
          HINDSIGHT_CP_DATAPLANE_API_URL = "http://127.0.0.1:${toString cfg.port}";
          NEXT_TELEMETRY_DISABLED = "1";
        };
        # Reuses the API's tenant key rather than a second copy in the secret.
        script = ''
          if [ -n "''${HINDSIGHT_API_TENANT_API_KEY-}" ]; then
            export HINDSIGHT_CP_DATAPLANE_API_KEY="$HINDSIGHT_API_TENANT_API_KEY"
          fi
          unset HINDSIGHT_API_TENANT_API_KEY
          exec ${lib.getExe controlPlane} --hostname 127.0.0.1 --port ${toString cfg.controlPlanePort}
        '';
        serviceConfig = {
          EnvironmentFile = cfg.environmentFile;
          DynamicUser = true;
          Restart = "on-failure";
          RestartSec = 10;
        };
      };
    };
  };
}
