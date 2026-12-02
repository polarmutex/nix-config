{
  flake.nixosModules.bifrost-service = {pkgs, ...}: let
    sources = import ../../../sources.nix;

    # Peer auth over the Unix socket as the service's DynamicUser `bifrost`.
    pg = {
      host = "/run/postgresql";
      port = "5432";
      user = "bifrost";
      db_name = "bifrost";
      ssl_mode = "disable";
    };
  in {
    # Tracking unstable (module + package) while Bifrost is moving fast.
    disabledModules = ["services/misc/bifrost.nix"];
    imports = ["${sources.nixpkgs-unstable}/nixos/modules/services/misc/bifrost.nix"];

    # Listens on 127.0.0.1:4000; how it's reached is per host.
    services.bifrost = {
      enable = true;
      package = pkgs.unstable.bifrost;
      port = 4000;
      # Only the stores are declared; providers and keys are managed in the UI
      # and persist in Postgres (config.json has no `providers` section, so the
      # default split mode leaves the DB's providers alone).
      settings = {
        config_store = {
          enabled = true;
          type = "postgres";
          config = pg // {password = "";};
        };
        logs_store = {
          enabled = true;
          type = "postgres";
          # The logs store rejects an empty password; peer auth never asks for
          # it, so this placeholder is never sent.
          config = pg // {password = "peer-auth";};
        };
      };
    };

    services.postgresql = {
      ensureDatabases = ["bifrost"];
      ensureUsers = [
        {
          name = "bifrost";
          ensureDBOwnership = true;
        }
      ];
    };

    systemd.services.bifrost = {
      # postgresql.target includes postgresql-setup (ensureUsers/Databases).
      after = ["postgresql.target"];
      requires = ["postgresql.target"];
    };
  };
}
