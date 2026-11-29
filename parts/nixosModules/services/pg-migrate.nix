{
  # Pull a service's postgres database and state dir from another host. Run on
  # the destination as a wheel user whose ssh key is authorized (with sudo) on
  # the source. The dump is restored into this host's postgres version, so a
  # move is also a major-version upgrade.
  flake.nixosModules.pg-migrate = {
    config,
    pkgs,
    ...
  }: {
    environment.systemPackages = [
      (pkgs.writeShellApplication {
        name = "pg-migrate";
        runtimeInputs = [pkgs.openssh pkgs.gnutar config.services.postgresql.package];
        text = ''
          usage() {
            cat >&2 <<'EOF'
          usage: pg-migrate db  <source-host> <database>  dump on source, restore here
                 pg-migrate dir <source-host> <path>      copy a state dir (owners kept by name)
          Stop the service on both hosts first. The database must already exist here
          (created by its NixOS service) and be empty.
          EOF
            exit 1
          }
          die() { echo "pg-migrate: $*" >&2; exit 1; }

          [ $# -eq 3 ] || usage
          cmd=$1 src=$2 target=$3
          sudo=/run/wrappers/bin/sudo

          case $cmd in
          db)
            q() { $sudo -u postgres psql -X -At -v ON_ERROR_STOP=1 -v db="$target" "$@"; }
            owner=$(q <<<"select pg_get_userbyid(datdba) from pg_database where datname = :'db'")
            [ -n "$owner" ] || die "database '$target' doesn't exist here; deploy its service first"
            tables=$(q -d "$target" <<<"select count(*) from pg_tables where schemaname not in ('pg_catalog', 'information_schema')")
            [ "$tables" = 0 ] || die "'$target' already has $tables tables here; refusing to overwrite"

            # --no-owner/--role: objects end up owned by the local db owner.
            # --no-acl: grants to roles that may not exist here are dropped.
            # --single-transaction: a failed restore leaves the db empty, so it can be retried.
            # shellcheck disable=SC2029 # target is %q-quoted for the remote shell
            ssh "$src" "sudo -u postgres pg_dump --format=custom $(printf %q "$target")" |
              $sudo -u postgres pg_restore --no-owner --no-acl --role="$owner" \
                --single-transaction --exit-on-error --dbname="$target"
            echo "restored '$target' from $src, owned by $owner"
            ;;
          dir)
            $sudo test -d "$target" || die "$target doesn't exist here; deploy its service first"
            # shellcheck disable=SC2029
            ssh "$src" "sudo tar -C $(printf %q "$target") -cpf - ." | $sudo tar -C "$target" -xpf -
            echo "copied $src:$target"
            ;;
          *) usage ;;
          esac
        '';
      })
    ];
  };
}
