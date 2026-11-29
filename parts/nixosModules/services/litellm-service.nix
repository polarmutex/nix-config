{
  flake.nixosModules.litellm-service = {
    config,
    pkgs,
    ...
  }: let
    # inherit (config.virtualisation.oci-containers) backend;
    cfg = config.services.litellm;

    port = 4000;
  in {
    # Listens on :4000 (host network); how it's reached is per host.
    virtualisation.oci-containers.containers = {
      litellm = {
        extraOptions = [
          # Using host network to access PostgreSQL Unix socket
          # Bridge networking would require PostgreSQL to listen on TCP
          "--network=host"
        ];
        # Pinned to v1.86.0 (main-stable as of 2026-05). Newer images run as
        # uid 65532 and strip `?host=` from DATABASE_URL (forcing TCP + password),
        # both of which break the root-over-socket ident auth below. nixpkgs'
        # litellm can't be used instead: its prisma client isn't generated.
        image = "ghcr.io/berriai/litellm@sha256:ebf2fc9bfcb186d34ddfd16bf4eb544e95bb8d3431aa616d39d9b16c73f54626";
        # Note: Cannot use port mapping with --network=host
        # ports = ["127.0.0.1:${builtins.toString port}:4000"];
        environment = {
          DATABASE_URL = "postgresql://litellm@localhost:5432/litellm?host=/run/postgresql";
          STORE_MODEL_IN_DB = "True"; # allows adding models to proxy via UI
        };
        environmentFiles = [config.sops.secrets.liteLLMAppSecret.path];
        volumes = [
          "/run/postgresql:/run/postgresql:ro"
        ];
      };
    };
    services = {
      # litellm = {
      #   enable = true;
      #   host = "0.0.0.0";
      #   port = port;
      #
      #   environmentFile = config.sops.secrets.liteLLMAppSecret.path;
      #   openFirewall = false;
      #   environment = {
      #     # DATABASE_URL = "postgresql:///litellm?host=/run/postgresql";
      #   };
      #   settings = {
      #     model_list = [];
      #   };
      # };
      postgresql = {
        authentication = ''
          local litellm litellm ident map=lllm
        '';
        identMap = ''
          lllm root litellm
        '';
        ensureDatabases = ["litellm"];
        ensureUsers = [
          {
            name = "litellm";
            ensureDBOwnership = true;
          }
        ];
      };
    };

    systemd.services.podman-litellm = {
      after = ["postgresql.service"];
      requires = ["postgresql.service"];
    };

    users.users.litellm = {
      description = "litellm Service";
      group = "litellm";
      isSystemUser = true;
      home = cfg.stateDir;
      useDefaultShell = true;
    };
    users.groups.litellm = {};
  };
}
