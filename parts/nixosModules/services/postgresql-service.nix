{
  # One PostgreSQL cluster per host, shared by every service on it. The version
  # and server settings live here; service modules only declare their own
  # databases/roles (ensureDatabases, ensureUsers, authentication lines).
  flake.nixosModules.postgresql-service = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.services.postgresql-service;
    pg = config.services.postgresql;
  in {
    options.services.postgresql-service = {
      package = lib.mkOption {
        type = lib.types.package;
        default = pkgs.postgresql_18;
        description = ''
          PostgreSQL major version for this host. Changing it points postgres at a
          new, empty data dir; run upgrade-pg-cluster (see upgradeTo) first.
        '';
      };

      upgradeTo = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        default = null;
        example = lib.literalExpression "pkgs.postgresql_18";
        description = ''
          When set, installs `upgrade-pg-cluster`, which pg_upgrades the current
          cluster into the data dir for this package. Afterwards set `package` to
          the same value and clear this.
        '';
      };
    };

    config = {
      services.postgresql = {
        enable = true;
        # Above normal priority so upstream service modules that pin their own
        # version (e.g. sparkyfitness) can't fork the host onto another cluster.
        package = lib.mkOverride 90 cfg.package;
      };

      environment.systemPackages = lib.optional (cfg.upgradeTo != null) (let
        newPostgres = cfg.upgradeTo;
        runuser = "${pkgs.util-linux}/bin/runuser -u postgres --";
      in
        pkgs.writeShellScriptBin "upgrade-pg-cluster" ''
          set -eux
          systemctl stop postgresql
          export NEWDATA="/var/lib/postgresql/${newPostgres.psqlSchema}"
          export NEWBIN="${newPostgres}/bin"
          export OLDDATA="${pg.dataDir}"
          export OLDBIN="${pg.finalPackage}/bin"
          install -d -m 0700 -o postgres -g postgres "$NEWDATA"
          cd "$NEWDATA"
          ${runuser} "$NEWBIN/initdb" -D "$NEWDATA" ${lib.escapeShellArgs pg.initdbArgs}
          ${runuser} "$NEWBIN/pg_upgrade" \
            --old-datadir "$OLDDATA" --new-datadir "$NEWDATA" \
            --old-bindir "$OLDBIN" --new-bindir "$NEWBIN" \
            "$@"
        '');
    };
  };
}
