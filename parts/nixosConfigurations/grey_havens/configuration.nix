{
  lib,
  config,
  inputs,
  self,
  withSystem,
  ...
}: let
  flakeCfg = config;
  sources = import ../../../.tack;
  evalConfig = import "${sources.nixpkgs}/nixos/lib/eval-config.nix";
  system = "x86_64-linux";
in {
  flake.nixosConfigurations.greyhavens = evalConfig {
    inherit system;
    pkgs = withSystem system ({pkgs, ...}: pkgs);
    modules = [
      {
        _module.args = {
          inherit inputs;
          self' = withSystem system ({self', ...}: self');
        };
      }
      self.nixosModules.host-greyhavens
      inputs.sops-nix.nixosModules.sops
      inputs.noshell.nixosModules.default
      inputs.ideaverse.nixosModules.default
      (import sources.nix-maid).nixosModules.default
      {
        programs.noshell.enable = true;
      }
    ];
  };

  flake.nixosModules.host-greyhavens = {
    pkgs,
    config,
    inputs,
    ...
  }: let
    # A oneshot unit publishing local endpoints as a Tailscale Service. Each
    # svc:<name> must be defined in the admin console (endpoints matching
    # these ports) and greyhavens approved as its host.
    tailscaleServe = svc: endpoints: let
      tailscale = lib.getExe config.services.tailscale.package;
    in {
      description = "Publish the Tailscale Service ${svc}";
      after = ["tailscaled.service" "tailscaled-autoconnect.service"];
      wants = ["tailscaled.service"];
      wantedBy = ["multi-user.target"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = map (e: "${tailscale} serve --service=${svc} ${e}") endpoints;
        ExecStop = "${tailscale} serve clear ${svc}";
        # tailscaled may not be logged in (or the service approved) yet.
        Restart = "on-failure";
        RestartSec = 10;
      };
    };
  in {
    imports = [
      # self.nixosModules.core
      self.nixosModules.doas
      self.nixosModules.nix
      self.nixosModules.openssh
      # self.nixosModules.kernel-hardening
      # self.nixosModules.server
      # services
      self.nixosModules.backups-service
      # self.nixosModules.fava-service
      self.nixosModules.bifrost-service
      self.nixosModules.forgejo-service
      self.nixosModules.hermes-agent-service
      # self.nixosModules.hindsight-service
      self.nixosModules.honcho-service
      self.nixosModules.miniflux-service
      # self.nixosModules.paperclip-service
      self.nixosModules.obsidian-xvfb-service
      self.nixosModules.pg-migrate
      self.nixosModules.postgresql-service
      # self.nixosModules.security-monitoring
      self.nixosModules.sparkyfitness-service
      self.nixosModules.tailscale
      self.nixosModules.syncthing
      self.nixosModules.umami-service
      # self.nixosModules.rex
      # apps
      # self.nixosModules.claude
      # self.nixosModules.claude-desktop
      flakeCfg.flake.wrappers.claude-code-daily-log.install
    ];

    # Disable documentation building to avoid missing path errors during remote builds
    # documentation.nixos.enable = lib.mkForce false;
    # documentation.nixos.options.warningsAreErrors = false;

    environment = {
      shells = lib.mkForce (with pkgs; [bash zsh]);

      extraInit = ''
        if [ -r ${config.sops.secrets.morgenApiToken.path} ]; then
          export MORGEN_API_KEY=$(cat ${config.sops.secrets.morgenApiToken.path})
        fi
      '';

      systemPackages = with pkgs; [
        neovim
        git-polar
        htop
        lazygit
        # Hermes Desktop's SSH connection runs `python3 -` here before startup.
        python3
        # Shadows the hermes CLI so other users (polar) run it as the hermes
        # user and reach the running instance; its state is owner-only.
        # Mirrors the module's effectivePackage (not exposed as an option) so
        # the CLI gets extraPythonPackages (honcho-ai) like the service does.
        (lib.hiPrio (writeShellScriptBin "hermes" ''
          hermes=${with config.services.hermes-agent;
            package.override (prev: {
              extraPythonPackages = (prev.extraPythonPackages or []) ++ extraPythonPackages;
              extraDependencyGroups = (prev.extraDependencyGroups or []) ++ extraDependencyGroups;
            })}/bin/hermes
          [ "$(id -un)" = hermes ] && exec "$hermes" "$@"
          exec sudo -iu hermes "$hermes" "$@"
        ''))
        # (writeShellScriptBin "hindsight-codex-login" ''
        #   set -e
        #   sudo -u hindsight mkdir -p ${config.services.hindsight.environment.CODEX_HOME}
        #   sudo -u hindsight env CODEX_HOME=${config.services.hindsight.environment.CODEX_HOME} \
        #     ${lib.getExe inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.codex} login --device-auth
        #   sudo systemctl restart hindsight
        # '')
        inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.herdr
        inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.herdr-core
        unstable.dix

        # Wakes polarbear from suspend over Wi-Fi (Wake-on-WLAN, see its config).
        # Sent on the LAN: a suspended polarbear is off the tailnet. APs often
        # don't deliver broadcasts to a sleeping Wi-Fi client, so also unicast
        # to its reserved IP (UniFi fixed IP; ARP pinned below).
        (writeShellScriptBin "wake-polarbear" ''
          ${lib.getExe wakeonlan} -i 10.10.10.236 e8:62:be:ee:3e:aa
          ${lib.getExe wakeonlan} -i 10.10.10.255 e8:62:be:ee:3e:aa
        '')
        # polarbear only lets this key run `systemctl suspend`. User and key are
        # explicit so it also works when run as root (doas/sudo).
        (writeShellScriptBin "sleep-polarbear" ''
          ssh -T -i /home/polar/.ssh/id_ed25519 -o IdentitiesOnly=yes polar@polarbear.taile84901.ts.net
        '')

        # One-time PG14 -> PG16 migration (umami, litellm) before enabling
        # sparkyfitness-service. Remove once the upgrade is done.
        # (let
        #   newPostgres = pkgs.postgresql_16;
        #   cfg = config.services.postgresql;
        #   runuser = "${pkgs.util-linux}/bin/runuser -u postgres --";
        # in
        #   pkgs.writeShellScriptBin "upgrade-pg-cluster" ''
        #     set -eux
        #     systemctl stop postgresql
        #     export NEWDATA="/var/lib/postgresql/${newPostgres.psqlSchema}"
        #     export NEWBIN="${newPostgres}/bin"
        #     export OLDDATA="${cfg.dataDir}"
        #     export OLDBIN="${cfg.finalPackage}/bin"
        #     install -d -m 0700 -o postgres -g postgres "$NEWDATA"
        #     cd "$NEWDATA"
        #     ${runuser} "$NEWBIN/initdb" -D "$NEWDATA" ${lib.escapeShellArgs cfg.initdbArgs}
        #     ${runuser} "$NEWBIN/pg_upgrade" \
        #       --old-datadir "$OLDDATA" --new-datadir "$NEWDATA" \
        #       --old-bindir "$OLDBIN" --new-bindir "$NEWBIN" \
        #       "$@"
        #   '')
        #
      ];
    };

    time.timeZone = "US/Eastern";

    networking = {
      hostName = "greyhavens";
      firewall.interfaces."tailscale0".allowedTCPPorts = [9119 9871];
    };

    services = {
      # claude-desktop.claudeCodePackage = config.wrappers.claude-code-polar.wrapper;

      obsidian-xvfb = {
        enable = true;
        user = "polar";
        vaultPath = "/home/polar/repos/personal/ideaverse";
      };

      # Primary Hermes agent. polarbear reaches it over SSH only: the CLI via
      # `ssh -t greyhavens hermes`, Desktop via an SSH connection that starts its
      # backend here on loopback (a non-loopback bind would need an auth provider).
      hermes-agent-service = {
        enable = true;
        model = "gpt-5.6-sol";
        # Merged into $HERMES_HOME/.env at activation (read by CLI and service).
        secretsFile = config.sops.secrets.hermesEnv.path;
      };
      hermes-agent = {
        # Runs as its own `hermes` user (module default) so it only sees the
        # vault through group permissions below. The SSH CLI and Desktop's SSH
        # backend log in as hermes too: hermes locks cron/state to owner-only modes.
        # ChatGPT subscription; log in once with `hermes auth add openai-codex`.
        settings.model.provider = "openai-codex";

        # Upstream's flake never passes a version, so builds report v0.0.0 (and
        # trip version checks like a profile's hermes_requires). The pin follows
        # v1.x release tags, and tack records the tag's version.
        package = inputs.hermes-agent.packages.${pkgs.stdenv.hostPlatform.system}.default.override {
          version = sources._meta.hermes-agent.version;
        };

        # Memory in Honcho's `personal` workspace (shared with Claude Code), as
        # polar talking to hermes; every gateway user (Telegram etc.) is polar.
        # honcho.json is the sops template hermes-honcho.json below. The plugin
        # sends a placeholder key to local URLs unless apiKey is set there, so
        # HONCHO_API_KEY in the environment is ignored. The key is a
        # workspace-scoped JWT:
        # `honcho-admin scripts/generate_jwt.py --workspace personal --print-only`.
        # The plugin itself is linked in below.
        settings.memory.provider = "honcho";
        # The plugin's one dependency, the Honcho Python SDK, from the same
        # pinned source as the server. httpx/pydantic/certifi come from Hermes.
        extraPythonPackages = [
          (config.services.hermes-agent.package.python.pkgs.buildPythonPackage {
            pname = "honcho-ai";
            version = "2.11.0";
            pyproject = true;
            src = "${config.services.honcho.src}/sdks/python";
            build-system = with config.services.hermes-agent.package.python.pkgs; [setuptools wheel];
            dontCheckRuntimeDeps = true;
          })
        ];

        # ideaverse librarian CLI, driven by aios/skills/librarian.md. The
        # package also ships the librarian profile's Hermes skill, a pointer
        # to that vault skill. qmd is the vault search the librarian shells out to.
        extraPackages = [pkgs.librarian pkgs.qmd];
        hermesHomeFiles."profiles/librarian/skills/knowledge-management/librarian-workflow/SKILL.md" = "${pkgs.librarian}/share/hermes/librarian-workflow/SKILL.md";
        # Gate for the hourly librarian cron job (created once with
        # `hermes -p librarian cron create`, see ideaverse-librarian's
        # docs/design.md). The default gateway multiplexes profiles, so it
        # ticks this job too. Copied, not linked: cron scripts must resolve
        # inside the profile's scripts/.
        hermesHomeFiles."profiles/librarian/scripts/librarian-scan.sh" = "${pkgs.librarian}/share/hermes/scripts/librarian-scan.sh";
      };

      tailscale.authKeyFile = config.sops.secrets.tailscaleAuthKey.path;

      syncthing = {
        cert = "${./syncthing-cert.pem}";
        key = config.sops.secrets.syncthingKey.path;
        settings = {
          devices.polarbear = {
            id = "ZYBIR74-3JRXYIG-AYP5PXI-QJCZB24-JEHVBHX-2VPKP5K-W47APVE-3LPM3AR";
            addresses = ["tcp://100.92.134.110:22000"];
          };
          devices.ipad-pro = {
            id = "X4X2KYD-63BXDR6-HQFRU4N-M3SMBFL-YFZV4PT-7UWQK2P-NRHEA4I-U7NCRQJ";
            addresses = ["tcp://100.117.52.50:22000"];
          };
          devices.iphone = {
            id = "QCFV4Z5-CUMSDJ7-PT6UYXT-WAGROMX-XVLNPQV-32T3TIS-5QZCT3M-OJHGEQ6";
            addresses = ["tcp://100.80.172.117:22000"];
          };
          # Synology; its copy of the folder should be Receive Only so
          # greyhavens stays the hub.
          devices.nas = {
            id = "QZ2AV4V-EZ6RGST-DJYMEDD-PPQSEXP-FW33M34-HPRJUJC-FGIUUFG-U37ZPAA";
            addresses = ["tcp://100.122.114.2:22000"];
          };
          folders."ideaverse-v2" = {
            path = "/home/polar/repos/personal/ideaverse";
            devices = ["polarbear" "ipad-pro" "iphone" "nas"];
            # Keeps aios' group-write ACL intact (see the tmpfiles rules).
            ignorePerms = true;
          };
        };
      };
    };

    wrappers.claude-code-daily-log.enable = true;

    # Installed on 26.05 (2026-11-29). Unset, it floats with nixpkgs and silently
    # changes stateful defaults on the next release.
    system.stateVersion = "26.05";

    # This host doesn't import core (which enables nh clean), so nothing GCs the store.
    nix.gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };

    sops = {
      # This will add secrets.yml to the nix store
      # You can avoid this by adding a string to the full path instead, i.e.
      # sops.defaultSopsFile = "/root/.sops/secrets/example.yaml";
      defaultSopsFile = ./secrets.yaml;
      age = {
        # This will automatically import SSH keys as age keys
        sshKeyPaths = ["/etc/ssh/ssh_host_ed25519_key"];
        # This is using an age key that is expected to already be in the filesystem
        keyFile = "/var/lib/sops-nix/key.txt";
        # This will generate a new key if the key specified above does not exist
        generateKey = true;
      };
      # This is the actual specification of the secrets.
      # sops.secrets.example-key = {};
      # sops.secrets."myservice/my_subdir/my_secret" = {};
      secrets = {
        bifrostEnv = {}; # BIFROST_SETUP_TOKEN
        umamiAppSecret = {
          mode = "444";
          group = "wheel";
          owner = "root";
        };
        cloudflaredTunnelCredentials = {};
        # openWebUiAppSecret = {
        #   mode = "444";
        #   group = "wheel";
        #   owner = "open-webui";
        # };
        # favaSSHPrivateKey = {
        #   mode = "0400";
        #   owner = "fava";
        # };
        # favaSSHKnownHosts = {
        #   mode = "0400";
        #   owner = "fava";
        # };
        # favaHtPasswd = {
        #   mode = "0400";
        #   owner = "nginx";
        # };
        githubAuth = {
          mode = "0400";
          owner = "root";
        };

        # telegramBotToken = {
        #   mode = "0400";
        #   owner = "polar";
        # };
        morgenApiToken = {
          mode = "0400";
          owner = "polar";
        };
        minifluxCredentials = {
          mode = "0400";
          owner = "root";
        };
        tailscaleAuthKey = {
          mode = "0400";
          owner = "root";
        };
        healthImportToken = {
          mode = "0400";
          owner = "polar";
        };
        syncthingKey = {
          mode = "0400";
          owner = "polar";
        };
        # HINDSIGHT_API_TENANT_API_KEY (what clients send as their bearer
        # token), HINDSIGHT_CP_ACCESS_KEY (the web UI's login)
        # hindsightEnv = {
        #   mode = "0400";
        #   owner = "root";
        # };
        # LLM_OPENAI_API_KEY (a Bifrost virtual key), AUTH_JWT_SECRET
        honchoEnv = {
          mode = "0400";
          owner = "root";
        };
        # MORGEN_API_KEY, OBSIDIAN_VAULT_PATH
        hermesEnv = {
          mode = "0400";
          owner = "root";
          restartUnits = ["hermes-agent.service"];
        };
        hermesHonchoApiKey = {};
      };
      templates."hermes-honcho.json" = {
        owner = "hermes";
        path = "${config.services.hermes-agent.stateDir}/.hermes/honcho.json";
        restartUnits = ["hermes-agent.service"];
        content = builtins.toJSON {
          hosts.hermes = {
            baseUrl = "http://127.0.0.1:${toString config.services.honcho.port}";
            apiKey = config.sops.placeholder.hermesHonchoApiKey;
            workspace = "personal";
            peerName = "polar";
            aiPeer = "hermes";
            pinUserPeer = true;
            schemaVersion = 2;
          };
        };
      };
    };

    # Headless Obsidian is started on demand (~/obsidian-headless start): running it
    # alongside the desktop Obsidian on polarbear causes Syncthing conflicts.
    systemd.services.obsidian-xvfb.wantedBy = lib.mkForce [];

    # wake-polarbear unicasts to polarbear, but a suspended polarbear can't
    # answer ARP, so pin its neighbor entry.
    systemd.services.polarbear-static-arp = {
      wantedBy = ["multi-user.target"];
      wants = ["network-online.target"];
      after = ["network-online.target"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${lib.getExe' pkgs.iproute2 "ip"} neigh replace 10.10.10.236 lladdr e8:62:be:ee:3e:aa dev enp2s0 nud permanent";
      };
    };

    # Forgejo is tailnet-only, published as the Tailscale Service svc:git
    # (https://git.taile84901.ts.net). Tailscale terminates HTTPS with the
    # ts.net cert (COOKIE_SECURE needs https) and forwards git-over-ssh on :22
    # to the system sshd. Needs greyhavens tagged and svc:git defined/approved
    # in the Tailscale admin console.

    #  git remote set-url origin git@git.taile84901.ts.net:<owner>/<repo>.git

    services.forgejo.settings.server = let
      host = "git.taile84901.ts.net";
    in {
      DOMAIN = host;
      ROOT_URL = "https://${host}/";
      SSH_DOMAIN = host;
    };
    systemd.services.forgejo-tailscale-serve = tailscaleServe "svc:git" [
      "--https=443 http://127.0.0.1:${toString config.services.forgejo.settings.server.HTTP_PORT}"
      "--tcp=22 tcp://127.0.0.1:22"
    ];

    # SparkyFitness is tailnet-only, published as the Tailscale Service
    # svc:fitness (https://fitness.taile84901.ts.net). Upstream's nginx vhost
    # (frontend + /api proxy) listens on loopback only; Tailscale terminates
    # HTTPS. Needs svc:fitness defined/approved in the Tailscale admin console.
    services.sparkyfitness = let
      host = "fitness.taile84901.ts.net";
    in {
      frontendUrl = "https://${host}";
      nginx.virtualHost = host;
    };
    services.nginx.virtualHosts.${config.services.sparkyfitness.nginx.virtualHost} = {
      listen = [
        {
          addr = "127.0.0.1";
          port = 3011;
        }
      ];
      extraConfig = ''
        access_log /var/log/nginx/sparkyfitness.access.log;
      '';
    };
    systemd.services.sparkyfitness-tailscale-serve = tailscaleServe "svc:fitness" [
      "--https=443 http://127.0.0.1:3011"
    ];

    # Miniflux (svc:rss) and Bifrost (svc:litellm) are tailnet-only too, served
    # straight from their loopback/host listeners without nginx.
    services.miniflux.config.BASE_URL = "https://rss.taile84901.ts.net/";
    systemd.services.miniflux-tailscale-serve = tailscaleServe "svc:rss" [
      "--https=443 http://${config.services.miniflux.config.LISTEN_ADDR}"
    ];
    services.bifrost.environmentFile = config.sops.secrets.bifrostEnv.path;
    # Setting `client` in config.json makes the file win over UI edits to client
    # settings whenever this section changes.
    services.bifrost.settings.client = {
      allowed_origins = ["https://litellm.taile84901.ts.net"];
      # Dashboard auth doesn't cover /v1; require a virtual key there.
      enforce_auth_on_inference = true;
    };
    systemd.services.bifrost-tailscale-serve = tailscaleServe "svc:litellm" [
      "--https=443 http://${config.services.bifrost.host}:${toString config.services.bifrost.port}"
    ];

    # # Hindsight (svc:memory, https://memory.taile84901.ts.net) is tailnet-only:
    # # the web UI at /, REST (/v1) and MCP (/mcp) beside it. REST and MCP need
    # # HINDSIGHT_API_TENANT_API_KEY as a bearer token. The LLM runs on the
    # # ChatGPT plan through a Codex login of hindsight's own (refresh tokens
    # # rotate, so it can't share hermes'); log in once with
    # # `hindsight-codex-login`. Codex can't do embeddings without API billing, so
    # # those run locally: Hindsight's own hs-embed-1 through ONNX Runtime, on
    # # CPU. Changing the embeddings model later needs `hindsight-admin reembed`.
    # # Needs svc:memory defined/approved in the Tailscale admin console.
    # services.hindsight = {
    #   environmentFile = config.sops.secrets.hindsightEnv.path;
    #   environment = {
    #     HINDSIGHT_API_TENANT_EXTENSION = "hindsight_api.extensions.builtin.tenant:ApiKeyTenantExtension";
    #     CODEX_HOME = "/var/lib/hindsight/codex";
    #     HINDSIGHT_API_LLM_PROVIDER = "openai-codex";
    #     HINDSIGHT_API_LLM_MODEL = "gpt-6-luna";
    #     HINDSIGHT_API_EMBEDDINGS_PROVIDER = "onnx";
    #     HINDSIGHT_API_EMBEDDINGS_ONNX_MODEL_ID = "hindsight-ai/hs-embed-1";
    #     HINDSIGHT_API_EMBEDDINGS_ONNX_DIMENSIONS = "384";
    #     # Mean pooling and normalizing (the defaults) match the model; it takes
    #     # no E5-style prefixes.
    #     HINDSIGHT_API_EMBEDDINGS_ONNX_QUERY_PREFIX = "";
    #     HINDSIGHT_API_EMBEDDINGS_ONNX_PASSAGE_PREFIX = "";
    #     # Default 512 truncates retain's ~3000-character chunks; the model
    #     # reads up to 8192.
    #     HINDSIGHT_API_EMBEDDINGS_ONNX_MAX_TOKENS = "1024";
    #     # No reranking model: on this Celeron, hs-rerank-1 cost ~0.2-1.5s per
    #     # candidate (6-80s a recall). RRF merges the retrievers' rankings.
    #     HINDSIGHT_API_RERANKER_PROVIDER = "rrf";
    #   };
    # };
    # # Skipped (instead of failing activation) until hindsight-codex-login has
    # # run; the helper restarts it.
    # systemd.services.hindsight.unitConfig.ConditionPathExists = "${config.services.hindsight.environment.CODEX_HOME}/auth.json";
    # # The web UI at /, the API's own paths routed to it.
    # systemd.services.hindsight-tailscale-serve = tailscaleServe "svc:memory" (
    #   ["--https=443 http://127.0.0.1:${toString config.services.hindsight.controlPlanePort}"]
    #   ++ map (path: "--https=443 --set-path=${path} http://127.0.0.1:${toString config.services.hindsight.port}${path}")
    #   ["/v1" "/mcp" "/docs" "/openapi.json" "/health"]
    # );

    # Honcho (svc:memory, https://memory.taile84901.ts.net) is tailnet-only: the
    # REST API, and the OpenConcho web UI at /ui. Both take JWTs signed by
    # AUTH_JWT_SECRET as bearer tokens (mint an admin one with
    # `honcho-admin scripts/generate_jwt.py --admin`). The LLM
    # and embeddings go through Bifrost's OpenAI-compatible /v1, so the models
    # are Bifrost's provider/model names and Bifrost needs a provider serving
    # each. Changing the embeddings model needs a matching VECTOR_DIMENSIONS
    # and a re-embed. Reuses Hindsight's svc:memory, already approved in the
    # Tailscale admin console; don't enable both.
    services.honcho = {
      environmentFile = config.sops.secrets.honchoEnv.path;
      environment = let
        bifrost = "http://${config.services.bifrost.host}:${toString config.services.bifrost.port}/v1";
        llm = "openai/gpt-5.4-mini";
        # The transport set explicitly keeps Honcho from stripping the
        # provider/ prefix Bifrost routes by.
        model = llm: prefix: {
          "${prefix}__TRANSPORT" = "openai";
          "${prefix}__MODEL" = llm;
        };
      in
        {
          AUTH_USE_AUTH = "true";
          LLM_OPENAI_BASE_URL = bifrost;
          EMBEDDING_MODEL_CONFIG__TRANSPORT = "openai";
          EMBEDDING_MODEL_CONFIG__MODEL = "openai/text-embedding-3-small";
          EMBEDDING_MODEL_CONFIG__OVERRIDES__BASE_URL = bifrost;
          # Dreams (the only source of deductive/inductive conclusions) more
          # often and with more to go on: the defaults (50 new conclusions per
          # peer pair, 8h apart) left most scopes and days without one, and
          # the brief hands each dream the conclusions added since the last.
          DREAM_DOCUMENT_THRESHOLD = "20";
          DREAM_MIN_HOURS_BETWEEN_DREAMS = "4";
          DREAM_BRIEF_ENABLED = "true";
        }
        // lib.mergeAttrsList (map (model llm) (
          [
            "DERIVER_MODEL_CONFIG"
            "SUMMARY_MODEL_CONFIG"
          ]
          ++ map (level: "DIALECTIC_LEVELS__${level}__MODEL_CONFIG") ["minimal" "low" "medium" "high" "max"]
        ))
        # The mini stopped after one small write per dream.
        // lib.mergeAttrsList (map (model "openai/gpt-5.4") [
          "DREAM_DEDUCTION_MODEL_CONFIG"
          "DREAM_INDUCTION_MODEL_CONFIG"
        ]);
    };
    services.honcho.uiHonchoUrl = "https://memory.taile84901.ts.net";
    # The API at /, the OpenConcho web UI at /ui.
    systemd.services.honcho-tailscale-serve = tailscaleServe "svc:memory" [
      "--https=443 http://127.0.0.1:${toString config.services.honcho.port}"
      "--https=443 --set-path=/ui http://127.0.0.1:${toString config.services.honcho.uiPort}/ui"
    ];

    # Homepage (svc:home, https://home.taile84901.ts.net) is a tailnet-only
    # dashboard linking the services above. Needs svc:home defined/approved in
    # the Tailscale admin console.
    services.homepage-dashboard = {
      enable = true;
      allowedHosts = "home.taile84901.ts.net,127.0.0.1:${toString config.services.homepage-dashboard.listenPort}";
      settings.title = "greyhavens";
      services = [
        {
          "Tailnet" = [
            {"Forgejo" = {href = "https://git.taile84901.ts.net";};}
            {"Miniflux" = {href = "https://rss.taile84901.ts.net";};}
            {"SparkyFitness" = {href = "https://fitness.taile84901.ts.net";};}
            {"Bifrost" = {href = "https://litellm.taile84901.ts.net";};}
            # {"Hindsight" = {href = "https://memory.taile84901.ts.net";};}
            {"Honcho" = {href = "https://memory.taile84901.ts.net/ui/";};}
          ];
        }
        {
          "Public" = [
            {"polarmutex.dev" = {href = "https://polarmutex.dev";};}
            {"Umami" = {href = "https://umami.polarmutex.dev";};}
          ];
        }
      ];
    };
    systemd.services.homepage-tailscale-serve = tailscaleServe "svc:home" [
      "--https=443 http://127.0.0.1:${toString config.services.homepage-dashboard.listenPort}"
    ];

    # The Quartz site (ideaverse-public), served by nginx on loopback for the
    # tunnel below.
    services.ideaverse.enable = true;

    # Hermes reads the vault through polar's `users` group (files are already
    # g+r) and writes only aios. The default ACL makes every writer's new files
    # group-writable there regardless of umask; syncthing's ignorePerms keeps it
    # from chmodding them back. The root is closed to everyone else.
    systemd.tmpfiles.rules = [
      "z /home/polar/repos/personal/ideaverse 0750 polar users -"
      "A+ /home/polar/repos/personal/ideaverse/aios - - - - g:users:rwX,d:g:users:rwX"
    ];
    # ProtectSystem=strict leaves /home read-only to the unit otherwise.
    systemd.services.hermes-agent.serviceConfig.ReadWritePaths = ["/home/polar/repos/personal/ideaverse/aios"];

    # Hermes' qmd keyword index of the vault (`qmd search -c ideaverse`, used by
    # the librarian), kept in its HOME (~/.cache/qmd, ~/.config/qmd). Adds the
    # collection if it's missing, then re-indexes before the librarian's hourly
    # run. No `qmd embed`: BM25 only, so no model download.
    systemd.services.qmd-ideaverse-update = {
      description = "Refresh Hermes' qmd index of the ideaverse vault";
      path = [pkgs.qmd];
      environment.HOME = config.services.hermes-agent.stateDir;
      serviceConfig = {
        Type = "oneshot";
        User = "hermes";
        WorkingDirectory = config.services.hermes-agent.stateDir;
      };
      script = ''
        qmd collection show ideaverse >/dev/null 2>&1 ||
          qmd collection add /home/polar/repos/personal/ideaverse --name ideaverse
        qmd update
      '';
    };
    systemd.timers.qmd-ideaverse-update = {
      wantedBy = ["timers.target"];
      timerConfig.OnCalendar = "*:55";
    };

    # GitHub runs the weekly update.yml cron (Thu ~8 PM ET) hours late, sometimes
    # past morning. If no run has started since Thursday 8 PM by Friday 7 AM,
    # dispatch one; workflow_dispatch starts immediately.
    systemd.services.update-pins-fallback = {
      description = "Dispatch nix-config update.yml if the scheduled run hasn't happened";
      after = ["network-online.target"];
      wants = ["network-online.target"];
      environment.HOME = "/tmp";
      serviceConfig = {
        Type = "oneshot";
        DynamicUser = true;
        PrivateTmp = true;
        LoadCredential = "github-token:${config.sops.secrets.githubAuth.path}";
      };
      script = ''
        export GH_TOKEN=$(cat "$CREDENTIALS_DIRECTORY/github-token")
        repo=polarmutex/nix-config
        since=$(date -u -d "@$(date -d 'last thursday 20:00' +%s)" +%Y-%m-%dT%H:%M:%SZ)
        runs=$(${lib.getExe pkgs.gh} run list -R "$repo" -w update.yml --created ">=$since" --json databaseId --jq length)
        if [ "$runs" -gt 0 ]; then
          echo "update.yml already ran since $since; nothing to do"
        else
          echo "no update.yml run since $since; dispatching"
          ${lib.getExe pkgs.gh} workflow run update.yml -R "$repo" --ref main
        fi
      '';
    };
    systemd.timers.update-pins-fallback = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnCalendar = "Fri 07:00"; # time.timeZone is US/Eastern
        Persistent = true;
      };
    };

    # Hermes' Honcho memory provider (hermes-plugin-honcho, from the pinned
    # Honcho source). Linked as plugins/honcho: Hermes finds memory providers
    # by directory name, which extraPlugins' nix-managed-* links don't match.
    systemd.tmpfiles.settings.hermes-honcho."${config.services.hermes-agent.stateDir}/.hermes/plugins/honcho"."L+".argument = "${config.services.honcho.src}/hermes-plugin-honcho";

    # The public site and umami (whose tracker script visitors' browsers load)
    # go out through a Cloudflare Tunnel: outbound-only, no open ports or ACME.
    # The tunnel was created with `cloudflared tunnel create polarmutex`; its
    # credentials JSON is the cloudflaredTunnelCredentials secret, and each
    # hostname is routed to it with `cloudflared tunnel route dns`.
    services.cloudflared = {
      enable = true;
      tunnels."2d3f28f9-8e85-4855-93db-297a68da82e3" = {
        credentialsFile = config.sops.secrets.cloudflaredTunnelCredentials.path;
        ingress = {
          "polarmutex.dev" = "http://127.0.0.1:${toString config.services.ideaverse.port}";
          "umami.polarmutex.dev" = "http://127.0.0.1:${toString config.services.umami.settings.PORT}";
        };
        default = "http_status:404";
      };
    };

    # pg-migrate pulls from polarvortex over tailscale.
    # TODO: greyhavens' polar key was hand-added to polarvortex's
    # ~/.ssh/authorized_keys for pg-migrate (passwordless root there). Keep it
    # while more services move over, then revoke:
    #   ssh polarvortex "sed -i '/AAAAIAaJ66ZeIDx7qUtj5dT6GhwSDyw+qoXv/d' ~/.ssh/authorized_keys"
    programs.ssh.knownHosts.polarbear = {
      hostNames = ["polarbear.taile84901.ts.net"];
      publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBfr34lHJaa5R6jolR/sHYnOVxJF41hhAbXbY7cGNdjj";
    };
    programs.ssh.knownHosts.polarvortex = {
      hostNames = ["polarvortex" "polarvortex.taile84901.ts.net" "100.98.53.125"];
      publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAUCCun1Zir0gpdkFhXxsub9RP6rjkPwKoDJRv8aksNj";
    };

    # Interactive config lives in polar's ~/.zshrc (maidModules.zsh); keep the
    # system zshrc from running its own compinit and prompt.
    programs.zsh = {
      enable = true;
      enableGlobalCompInit = false;
      promptInit = "";
    };

    # Rex server runs as polar (so sessions are polar's shells) and is reachable from
    # the iOS app at https://polarvortex.<tailnet>.ts.net:7297 via Tailscale Serve.
    # services.rex = {
    #   user = "polar";
    #   group = "users";
    #   tailscaleServe.enable = true;
    # };

    users.users.polar = {
      shell = pkgs.zsh;
      uid = 1001;
      # polar's maid user services need its user manager running at boot.
      linger = true;
      isNormalUser = true;
      homeMode = "711";
      extraGroups = [
        "wheel"
        "networkmanager"
      ];
      initialHashedPassword = "$6$p/7P2dlx4xBEV72W$Ooep2JnmTJhTnexObNtAt3CNqRIhqgA2cD4bZtWMXOYAP.yBig8XToII0Fxy2Kc/Q12gep7Uqfsq6wIxRv7f21";
      openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHbz2XTIkG243vLbwjtQiVjprh8xpqLbM8VYz+bGZwlp polarbear"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJ6Rnxl/kRa8i/Ekbu80BhJjursrirI9ak+Eidjw4aF5 herdr-mobile"
        # herdr iOS app on the phone
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIE/ZSvEUmYD8nHYz56w2wUlSgYw9+nbTSwm2raKvS09b herdr-mobile"
      ];
      maid = {
        imports = [
          flakeCfg.flake.maidModules.ideaverse-sync
          # flakeCfg.flake.maidModules.claude-desktop-xvfb
          flakeCfg.flake.maidModules.claude-dailylog
          flakeCfg.flake.maidModules.health-import-listener
          flakeCfg.flake.maidModules.pi
          flakeCfg.flake.maidModules.zsh
        ];

        pi.settings.skills = ["/home/polar/repos/personal/ideaverse/aios/skills"];

        file.home = {
          # Keep syncthing out of the vault's .git directory so it doesn't
          # race with this host's git-based backup sync. Bytecode stays per-host.
          "repos/personal/ideaverse/.stignore".source = pkgs.writeText "ideaverse-stignore" "/.git\n/.obsidian/workspace*.json\n/.obsidian/plugins/snipd-official/data.json\n(?d).DS_Store\n(?d)__pycache__\n";
          "obsidian-headless".source = pkgs.writeShellScript "obsidian-headless" (builtins.readFile ../obsidian-headless.sh);
        };

        claude-dailylog = {
          claudePackage = config.wrappers.claude-code-daily-log.wrapper;
          claudeBinName = "claude-daily-log";
          hcPackage = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.herdr-core;
          # morgenApiTokenPath = config.sops.secrets.morgenApiToken.path;
          # claudeArgs = ["--dangerously-skip-permissions"];
        };

        # claude-desktop-xvfb = {
        #   claudeDesktopPackage = inputs.claude-desktop.packages.${pkgs.stdenv.hostPlatform.system}.default;
        # };

        health-import-listener = {
          importDir = "/home/polar/repos/personal/ideaverse/+/health auto export";
          tokenFile = config.sops.secrets.healthImportToken.path;
        };

        ideaverse-sync = {
          repoPath = "/home/polar/repos/personal/ideaverse";
          platform = "greyhavens";
        };
      };
    };

    services.openssh.settings.AllowUsers = ["hermes"];
    users.users.hermes.extraGroups = ["users"];
    users.users.hermes.openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHbz2XTIkG243vLbwjtQiVjprh8xpqLbM8VYz+bGZwlp polarbear"
    ];

    users.users.root = {
      initialHashedPassword = "$6$XvQOK8GW5DiRzqhR$g2LCu4rz2OfHRmYUbzaxTn/hz0h8IEHREG3/oW6U/8N3miFxUoYhIiLNjoS0cZXQHqgcaVAv5y1t4.eKxZi/..";
      shell = pkgs.bashInteractive;
    };
  };
}
