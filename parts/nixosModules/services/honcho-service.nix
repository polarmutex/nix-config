{
  # Honcho agent memory server (https://honcho.dev). Upstream has no build
  # system or published image; it runs from a source checkout, so this is the
  # source tree plus a Python env from nixpkgs. Which LLM and embeddings it uses
  # is per host (services.honcho.environment).
  flake.nixosModules.honcho-service = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.services.honcho;

    version = "3.8.0";
    src = pkgs.fetchFromGitHub {
      owner = "plastic-labs";
      repo = "honcho";
      tag = "v${version}";
      hash = "sha256-rvJBLfZbzMQGjn/iqfT92O6+wuKMgvEq2dad5kqU+lg=";
    };

    python = pkgs.unstable.python313.withPackages (ps: let
      # Not in nixpkgs; imported by every paginated route.
      sqlakeyset = ps.buildPythonPackage rec {
        pname = "sqlakeyset";
        version = "2.0.1787969905";
        format = "wheel";
        src = ps.fetchPypi {
          inherit pname version format;
          dist = "py3";
          python = "py3";
          hash = "sha256-w+GKjeIxyQrn5EtL/K8y+IAMYLtTWI5A06vYtvdxINE=";
        };
        dependencies = with ps; [packaging python-dateutil sqlalchemy];
      };
    in
      # pyproject's dependencies. Version pins aren't enforced when running
      # from source; langfuse (4 vs >=5, only imported with tracing on) and
      # arro3 (0.8 vs 0.9) lag nixpkgs-wise. turbopuffer is left out: it's only
      # imported for VECTOR_STORE_TYPE=turbopuffer (the default is pgvector).
      with ps;
        [
          fastapi
          python-dotenv
          sqlalchemy
          fastapi-pagination
          pgvector
          sentry-sdk
          anthropic
          greenlet
          psycopg
          httpx
          rich
          nanoid
          alembic
          pyjwt
          tenacity
          tiktoken
          langfuse
          openai
          pydantic
          pydantic-settings
          google-genai
          pypdf
          typing-extensions
          json-repair
          redis
          cashews
          prometheus-client
          cloudevents
          sqlakeyset
          arro3-core
          arro3-io
        ]
        ++ fastapi.optional-dependencies.standard-no-fastapi-cloud-cli);

    environment =
      {
        # Peer auth over the Unix socket as the `honcho` user.
        DB_CONNECTION_URI = "postgresql+psycopg://honcho@/honcho?host=/run/postgresql";
        HOME = "/var/lib/honcho";
        PYTHONDONTWRITEBYTECODE = "1";
      }
      // cfg.environment;

    serviceConfig = {
      # src/ is imported relative to the working directory.
      WorkingDirectory = src;
      EnvironmentFile = cfg.environmentFile;
      User = "honcho";
      Group = "honcho";
      StateDirectory = "honcho";
      Restart = "on-failure";
      RestartSec = 10;
    };

    # OpenConcho (https://github.com/offendingcommit/openconcho), a web UI for
    # Honcho: a static SPA built for /ui/. Its requests go to /ui/api/* with
    # the target Honcho in an X-Honcho-Upstream header for a proxy to follow;
    # the nginx vhost below ignores the header and always proxies to this
    # Honcho.
    openconcho = pkgs.unstable.stdenv.mkDerivation (finalAttrs: {
      pname = "openconcho-web";
      version = "0.17.1";
      src = pkgs.fetchFromGitHub {
        owner = "offendingcommit";
        repo = "openconcho";
        tag = "v${finalAttrs.version}";
        hash = "sha256-E9KSo5kq1XFa0ArkswuW+kSoAaOEfJ43/Uf7gtlQNgw=";
      };
      pnpmWorkspaces = ["@openconcho/web..."];
      pnpmDeps = pkgs.unstable.fetchPnpmDeps {
        inherit (finalAttrs) pname version src pnpmWorkspaces;
        pnpm = pkgs.unstable.pnpm_10;
        fetcherVersion = 3;
        hash = "sha256-0BSFFEYGR+7c8yYn4BQo3n0BHVaJF0MD7JVoJRI5Xjo=";
      };
      nativeBuildInputs = with pkgs.unstable; [nodejs_22 pnpm_10 pnpmConfigHook];
      buildPhase = ''
        runHook preBuild
        pnpm --filter @openconcho/web build --base /ui/
        runHook postBuild
      '';
      # Under ui/ so nginx can serve it with `root` at the same path.
      installPhase = ''
        runHook preInstall
        mkdir -p $out
        cp -r packages/web/dist $out/ui
        runHook postInstall
      '';
    });
  in {
    options.services.honcho = {
      port = lib.mkOption {
        type = lib.types.port;
        default = 8000;
      };
      environment = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = {};
        description = "Extra Honcho settings (non-secret), e.g. LLM_OPENAI_BASE_URL.";
      };
      environmentFile = lib.mkOption {
        type = lib.types.path;
        description = ''
          Systemd EnvironmentFile with the secrets, e.g. LLM_OPENAI_API_KEY and
          AUTH_JWT_SECRET.
        '';
      };
      uiPort = lib.mkOption {
        type = lib.types.port;
        default = 8001;
        description = "Loopback port of the nginx vhost serving OpenConcho at /ui/.";
      };
      src = lib.mkOption {
        type = lib.types.package;
        readOnly = true;
        default = src;
        description = "The pinned Honcho source (also holds hermes-plugin-honcho and the Python SDK).";
      };
      uiHonchoUrl = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = "Honcho URL OpenConcho's first instance is seeded with (display only; the proxy is fixed).";
      };
    };

    config = {
      services.postgresql = {
        extensions = ps: [ps.pgvector];
        ensureDatabases = ["honcho"];
        ensureUsers = [
          {
            name = "honcho";
            ensureDBOwnership = true;
          }
        ];
      };
      # The migrations create these only if they can; create them as the
      # superuser rather than making them trusted for honcho's role.
      systemd.services.postgresql-setup.postStart = ''
        psql -d honcho -c 'CREATE EXTENSION IF NOT EXISTS vector; CREATE EXTENSION IF NOT EXISTS pg_trgm; CREATE EXTENSION IF NOT EXISTS btree_gin;'
      '';

      users.users.honcho = {
        isSystemUser = true;
        group = "honcho";
        home = "/var/lib/honcho";
      };
      users.groups.honcho = {};

      systemd.services.honcho = {
        description = "Honcho agent memory API";
        wantedBy = ["multi-user.target"];
        # postgresql.target includes postgresql-setup (ensureUsers/Databases).
        after = ["postgresql.target" "network-online.target"];
        requires = ["postgresql.target"];
        wants = ["network-online.target"];
        inherit environment;
        serviceConfig =
          serviceConfig
          // {
            # Locked Alembic upgrade, as upstream's container entrypoint does.
            ExecStartPre = "${python}/bin/python -m src.migrate";
            ExecStart = "${python}/bin/fastapi run --host 127.0.0.1 --port ${toString cfg.port} src/main.py";
          };
      };

      # Background worker: representations, summaries, peer cards, dreams.
      systemd.services.honcho-deriver = {
        description = "Honcho deriver";
        wantedBy = ["multi-user.target"];
        # After the API so its migrations have run.
        after = ["honcho.service"];
        requires = ["honcho.service"];
        inherit environment;
        serviceConfig =
          serviceConfig
          // {
            ExecStart = "${python}/bin/python -m src.deriver";
          };
      };

      services.nginx = {
        enable = true;
        virtualHosts.openconcho = {
          listen = [
            {
              addr = "127.0.0.1";
              port = cfg.uiPort;
            }
          ];
          root = openconcho;
          # Behind Tailscale nginx sees 127.0.0.1:<uiPort>; keep redirects
          # (/ui -> /ui/) relative.
          extraConfig = "absolute_redirect off;";
          locations = {
            "= /ui".return = "301 /ui/";
            "^~ /ui/api/" = {
              proxyPass = "http://127.0.0.1:${toString cfg.port}/";
              extraConfig = ''
                proxy_set_header X-Honcho-Upstream "";
                client_max_body_size 50m;
              '';
            };
            # Runtime config the Docker image writes at start.
            "= /ui/config.js".extraConfig = ''
              default_type application/javascript;
              add_header Cache-Control "no-cache";
              return 200 'window.__OPENCONCHO_DEFAULT_HONCHO_URL__ = "${cfg.uiHonchoUrl}";';
            '';
            # SPA fallback for the client-side routes.
            "/ui/".tryFiles = "$uri $uri/ /ui/index.html";
          };
        };
      };

      # honcho-admin <script> [args]: runs Python in the source tree as the
      # service user with its environment and secrets, e.g.
      # `honcho-admin scripts/generate_jwt.py --admin`.
      environment.systemPackages = [
        (pkgs.writeShellScriptBin "honcho-admin" ''
          if [ -t 0 ]; then io=--pty; else io=--pipe; fi
          exec sudo systemd-run --quiet --wait --collect "$io" --uid=honcho --gid=honcho \
            -p WorkingDirectory=${src} -p EnvironmentFile=${cfg.environmentFile} \
            ${lib.concatStringsSep " " (lib.mapAttrsToList (n: v: lib.escapeShellArg "--setenv=${n}=${v}") environment)} \
            ${python}/bin/python "$@"
        '')
        # honcho-import-chatgpt < chatgpt-export.zip (see the script for options)
        (pkgs.writeShellScriptBin "honcho-import-chatgpt" ''
          exec honcho-admin ${./honcho-import-chatgpt.py} --url http://127.0.0.1:${toString cfg.port} "$@"
        '')
      ];
    };
  };
}
