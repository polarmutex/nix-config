{
  # Nightly restic backups of greyhavens' service state to the NAS and the
  # MacBook (whose own cloud backup gives the off-site copy). Postgres is
  # dumped first so restic snapshots consistent SQL, not live data files.
  #
  # Restoring needs the restic password, which lives only in sops here: keep a
  # copy of resticPassword outside this host (e.g. a password manager).
  flake.nixosModules.backups-service = {
    config,
    lib,
    ...
  }: let
    dumpDir = config.services.postgresqlBackup.location;
    sftpArgs = "-i ${config.sops.secrets.resticSshKey.path} -o StrictHostKeyChecking=accept-new";
    backup = repository: startAt: {
      inherit repository;
      initialize = true;
      passwordFile = config.sops.secrets.resticPassword.path;
      extraOptions = ["sftp.args='${sftpArgs}'"];
      paths = [
        dumpDir
        "/var/lib/forgejo"
        "/var/lib/sparkyfitness"
        "/home/polar/repos/personal/ideaverse"
        # sops decrypts with the host key; without it a rebuilt host can't
        # read any secret.
        "/etc/ssh/ssh_host_ed25519_key"
        "/etc/ssh/ssh_host_ed25519_key.pub"
      ];
      pruneOpts = ["--keep-daily 7" "--keep-weekly 4" "--keep-monthly 12"];
      timerConfig = {
        OnCalendar = startAt;
        Persistent = true;
        RandomizedDelaySec = "15m";
      };
    };
  in {
    services.postgresqlBackup = {
      enable = true;
      databases = ["git" "sparkyfitness_db" "miniflux" "umami" "bifrost"];
      compression = "zstd";
      startAt = "*-*-* 01:15:00";
    };

    services.restic.backups = {
      # Synology: SFTP enabled in DSM, user `restic`, shared folder `backups`.
      nas = backup "sftp:restic@nas.taile84901.ts.net:/backups/greyhavens" "*-*-* 02:00:00";
      # macOS Remote Login enabled for the user below. Midday, when the laptop
      # is likely awake; retries hourly otherwise (see below).
      macbook = backup "sftp:brian@macbook-air.taile84901.ts.net:Backups/greyhavens" "*-*-* 12:00:00 US/Eastern";
    };

    # The MacBook is usually asleep at 03:00, so keep retrying hourly until it's
    # back on the tailnet. While the unit waits to restart, the timer's next
    # firing is a no-op, so runs never overlap.
    systemd.services.restic-backups-macbook = {
      serviceConfig = {
        Restart = "on-failure";
        RestartSec = "1h";
      };
      unitConfig.StartLimitIntervalSec = 0;
    };

    programs.ssh.knownHosts.nas = {
      hostNames = ["nas.taile84901.ts.net"];
      publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHuRo5T3s33WLFtmYhZ47R35ZJoaFgYxrzCaDb7dhkua";
    };
    programs.ssh.knownHosts.macbook-air = {
      hostNames = ["macbook-air.taile84901.ts.net"];
      publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOPHRGNuFeuzPCV/+uKiDQbR+a/I36o4hkUju459C0q4";
    };

    sops.secrets = {
      resticPassword = {};
      resticSshKey = {};
    };
  };
}
