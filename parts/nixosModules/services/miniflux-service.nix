{
  flake.nixosModules.miniflux-service = {config, ...}: {
    # How it's reached (BASE_URL, proxy/exposure) is per host.
    services.miniflux = {
      enable = true;
      config = {
        CLEANUP_FREQUENCY = "48";
        LISTEN_ADDR = "127.0.0.1:8787";
      };
      adminCredentialsFile = config.sops.secrets.minifluxCredentials.path;
    };
  };
}
