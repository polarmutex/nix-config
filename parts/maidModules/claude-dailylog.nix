{
  flake.maidModules.claude-dailylog = {
    pkgs,
    config,
    lib,
    ...
  }: {
    options.claude-dailylog = {
      claudePackage = lib.mkOption {
        type = lib.types.package;
        description = "Claude-code package or wrapper to run in the dailylog session";
      };
      claudeBinName = lib.mkOption {
        type = lib.types.str;
        default = "claude";
        description = "Binary name within claudePackage";
      };
      hcPackage = lib.mkOption {
        type = lib.types.package;
        description = "herdr-core package (provides hc) that keeps the dailylog terminal alive";
      };
      zellijPackage = lib.mkOption {
        type = lib.types.package;
        default = pkgs.unstable.zellij;
        description = "Zellij package";
      };
      sessionName = lib.mkOption {
        type = lib.types.str;
        default = "claude-dailylog-session";
        description = "Zellij session name (not used with herdr)";
      };
      agentName = lib.mkOption {
        type = lib.types.str;
        default = "claude-daily-log";
        description = "hc terminal name used as target for send commands (1-32 of a-z 0-9 - _)";
      };
      herdrSpace = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = "ideaverse";
        description = ''
          Herdr space id to show the terminal in (its tab id is agentName). Herdr
          creates the space if it doesn't know the id. null keeps it hidden in the
          background (still reachable with `hc attach`).
        '';
      };
      claudeArgs = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [];
        description = "Extra arguments passed to the claude binary";
        example = ["--dangerously-skip-permissions"];
      };
      workingDirectory = lib.mkOption {
        type = lib.types.str;
        default = "/home/polar/repos/personal/ideaverse";
      };
      # morgenApiTokenPath = lib.mkOption {
      #   type = lib.types.str;
      #   description = "Path to the morgen API token secret file";
      # };
      dailyPrompt = lib.mkOption {
        type = lib.types.str;
        default = ''read @me.md , @"aios/maps/Vault Map.md" , and @"aios/maps/Skill Map.md" and run the daily brief'';
      };
      promptTime = lib.mkOption {
        type = lib.types.str;
        default = "*-*-* 06:00:00";
        description = "OnCalendar expression for the daily prompt timer";
      };
    };

    config = let
      cfg = config.claude-dailylog;
      # useHerdr = cfg.herdrPackage != null;
      claudeBin = "${cfg.claudePackage}/bin/${cfg.claudeBinName}";
      # Herdr only shows hc terminals carrying its space/tab labels.
      herdrLabels = lib.optionalString (cfg.herdrSpace != null) (lib.escapeShellArgs [
        "--label"
        "herdr.space=${cfg.herdrSpace}"
        "--label"
        "herdr.tab=${cfg.agentName}"
      ]);
      # morgenEnv = ''
      #   if [ -r ${cfg.morgenApiTokenPath} ]; then
      #     export MORGEN_API_KEY=$(${pkgs.coreutils}/bin/cat ${cfg.morgenApiTokenPath})
      #   fi
      # '';
    in {
      systemd.services.claude-dailylog =
        # if useHerdr
        # then let
        let
          startScript = pkgs.writeShellScript "hc-claude-dailylog-start" ''
            set -euo pipefail
            HC="${cfg.hcPackage}/bin/hc"
            # Replace any running session so a restart picks up a new wrapper.
            # kill exits 3 once --rm has already removed the terminal.
            if $HC get ${cfg.agentName} >/dev/null 2>&1; then
              $HC kill ${cfg.agentName} >/dev/null 2>&1 || true
            fi
            # --no-parent: otherwise it ends when this oneshot script exits.
            # The core starts itself on demand (via systemd-run), so no server unit.
            $HC run --bg --no-parent --rm --name ${cfg.agentName} ${herdrLabels} \
              --cwd ${lib.escapeShellArg cfg.workingDirectory} \
              -- ${lib.escapeShellArgs ([claudeBin] ++ cfg.claudeArgs)}
          '';
        in {
          description = "hc claude dailylog terminal (${cfg.agentName})";
          wantedBy = ["default.target"];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = "yes";
            WorkingDirectory = cfg.workingDirectory;
            ExecStart = startScript;
            Restart = "on-failure";
            RestartSec = "10s";
          };
        };

      # else let
      #   layout = pkgs.writeText "claude-dailylog-layout.kdl" ''
      #     layout {
      #       pane name="${cfg.agentName}" command="${claudeBin}" {}
      #     }
      #   '';
      #   startScript = pkgs.writeShellScript "zellij-claude-dailylog-start" ''
      #     ${morgenEnv}
      #     ZELLIJ="${cfg.zellijPackage}/bin/zellij"
      #     $ZELLIJ delete-session ${cfg.sessionName} --force 2>/dev/null || true
      #     $ZELLIJ --layout ${layout} attach --create-background ${cfg.sessionName}
      #   '';
      #   stopScript = pkgs.writeShellScript "zellij-claude-dailylog-stop" ''
      #     ${cfg.zellijPackage}/bin/zellij delete-session ${cfg.sessionName} --force 2>/dev/null || true
      #   '';
      # in {
      #   description = "Persistent zellij claude dailylog session (${cfg.sessionName})";
      #   wantedBy = ["default.target"];
      #   environment = {
      #     TERM = "xterm-256color";
      #     SHELL = "${pkgs.bashInteractive}/bin/bash";
      #   };
      #   serviceConfig = {
      #     Type = "oneshot";
      #     RemainAfterExit = "yes";
      #     WorkingDirectory = cfg.workingDirectory;
      #     ExecStart = startScript;
      #     ExecStop = stopScript;
      #   };
      # };

      systemd.services.claude-dailylog-prompt = let
        promptScript =
          # if useHerdr
          # then
          pkgs.writeShellScript "hc-claude-dailylog-prompt" ''
            set -euo pipefail
            HC="${cfg.hcPackage}/bin/hc"
            # claude-dailylog is RemainAfterExit, so "active" doesn't mean the terminal is alive.
            # Check it's still Claude: Herdr enables hc keep, which swaps a lost program
            # for a shell under the same name (and a shell reports no status).
            if ! $HC get ${cfg.agentName} --json 2>/dev/null \
              | ${pkgs.jq}/bin/jq -e '.state == "live" and .status.app == "claude-code"' >/dev/null; then
              echo "claude not running in ${cfg.agentName}; restarting claude-dailylog.service" >&2
              ${pkgs.systemd}/bin/systemctl --user restart claude-dailylog.service
            fi
            # A send to a still-booting agent can be dropped, so wait for it to settle,
            # then fail loudly instead of typing into a busy/unready session.
            # `--if idle` can't be used: after a finished turn the status is "done", not "idle".
            send_if_ready() {
              local state
              state=$($HC get ${cfg.agentName} --json | ${pkgs.jq}/bin/jq -r '.status.state')
              case "$state" in
                idle | done) $HC send ${cfg.agentName} "$1" ;;
                *) echo "${cfg.agentName} is $state, not idle/done; not sending" >&2; return 1 ;;
              esac
            }
            $HC wait ${cfg.agentName} --timeout 60 || true
            send_if_ready "/clear"
            sleep 1
            $HC wait ${cfg.agentName} --timeout 10 || true
            send_if_ready ${lib.escapeShellArg cfg.dailyPrompt}
          '';
        # else
        #   pkgs.writeShellScript "zellij-claude-dailylog-prompt" ''
        #     ZELLIJ="${cfg.zellijPackage}/bin/zellij"
        #     PANE_ID=$($ZELLIJ --session ${cfg.sessionName} action list-panes | ${pkgs.gawk}/bin/awk 'NR>1 && $2=="terminal" {print $1; exit}')
        #     $ZELLIJ --session ${cfg.sessionName} action write-chars --pane-id "$PANE_ID" "/clear"
        #     $ZELLIJ --session ${cfg.sessionName} action send-keys --pane-id "$PANE_ID" "Enter"
        #     sleep 1
        #     $ZELLIJ --session ${cfg.sessionName} action write-chars --pane-id "$PANE_ID" "${cfg.dailyPrompt}"
        #     $ZELLIJ --session ${cfg.sessionName} action send-keys --pane-id "$PANE_ID" "Enter"
        #   '';
      in {
        description = "Send daily brief prompt to claude dailylog session";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = promptScript;
        };
      };

      systemd.timers.claude-dailylog-prompt = {
        description = "Daily prompt timer for claude dailylog";
        wantedBy = ["timers.target"];
        timerConfig = {
          OnCalendar = cfg.promptTime;
          Persistent = true;
        };
      };
    };
  };
}
