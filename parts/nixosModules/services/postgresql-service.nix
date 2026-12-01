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
          export NEWBIN="${newPostgres}/bin"
          export OLDDATA="${pg.dataDir}"
          export OLDBIN="${pg.finalPackage}/bin"

          check=0
          live=()
          for arg in "$@"; do
            case $arg in -c | --check) check=1 ;; esac
          done

          if [ "$check" = 1 ]; then
            # pg_upgrade --check works against the running old server; build the
            # new cluster in a scratch dir so nothing is left behind.
            NEWDATA=$(mktemp -d /var/lib/postgresql/upgrade-check.XXXXXX)
            trap 'rm -rf "$NEWDATA"' EXIT
            live=(--old-port ${toString pg.settings.port} --socketdir /run/postgresql)
          else
            NEWDATA="/var/lib/postgresql/${newPostgres.psqlSchema}"
            if [ -e "$NEWDATA" ] && [ -n "$(ls -A "$NEWDATA")" ]; then
              echo "upgrade-pg-cluster: $NEWDATA is not empty; remove it first" >&2
              exit 1
            fi
            systemctl stop postgresql
            # Copy mode leaves the old cluster intact, so bring it back on failure.
            trap 'systemctl start postgresql' ERR
          fi
          export NEWDATA
          install -d -m 0700 -o postgres -g postgres "$NEWDATA"
          cd "$NEWDATA"

          # pg_upgrade needs both clusters to agree on data checksums, and
          # PG18's initdb enables them by default.
          if LC_ALL=C ${runuser} "$OLDBIN/pg_controldata" "$OLDDATA" \
            | grep -q '^Data page checksum version: *0$'; then
            checksums=${if lib.versionAtLeast newPostgres.version "18" then "--no-data-checksums" else ""}
          else
            checksums=--data-checksums
          fi

          ${runuser} "$NEWBIN/initdb" -D "$NEWDATA" $checksums ${lib.escapeShellArgs pg.initdbArgs}
          ${runuser} "$NEWBIN/pg_upgrade" \
            --old-datadir "$OLDDATA" --new-datadir "$NEWDATA" \
            --old-bindir "$OLDBIN" --new-bindir "$NEWBIN" \
            "''${live[@]}" "$@"
        '');
    };
  };
}
