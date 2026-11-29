{inputs, ...}: {
  flake.nixosModules.sparkyfitness-service = {config, ...}: {
    imports = [inputs.sparkyfitness.nixosModules.sparkyfitness];

    # Systemd EnvironmentFile with:
    #   SPARKY_FITNESS_DB_PASSWORD, SPARKY_FITNESS_APP_DB_PASSWORD,
    #   SPARKY_FITNESS_API_ENCRYPTION_KEY, BETTER_AUTH_SECRET
    sops.secrets.sparkyfitnessEnv = {
      mode = "0400";
      owner = "root";
    };

    # How it's reached (frontendUrl, nginx.virtualHost and its listen/TLS) is per host.
    services.sparkyfitness = {
      enable = true;
      environmentFile = config.sops.secrets.sparkyfitnessEnv.path;
      # Upstream sets services.postgresql.package from this; follow the host's
      # shared postgres (needs >= 15) so they never disagree.
      database.package = config.services.postgresql-service.package;
    };
  };
}
