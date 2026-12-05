

dump-gnome:
    dconf dump /org/gnome/ > misc/dconf-gnome

private_pins := "monolisa-font-flake,beancount-repo"

# Update only private forge-hosted tack pins
update-private:
    tack update monolisa-font-flake beancount-repo

# Update all public tack pins (excludes private forge-hosted pins)
update-public:
    tack update --exclude {{private_pins}}
    just update-rex

# Update all tack pins (both public and private)
update-all:
    tack update
    just update-rex

# Re-pin rex to the newest preview release (tack can't follow its Link rel="immutable" header)
update-rex:
    #!/bin/sh
    set -eu
    url=$(curl -fsSI https://pkgs.superlogical.com/rex/nix/preview.tar.gz \
      | sed -n 's/^link: <\([^>]*\)>; *rel="immutable".*/\1/Ip' | tr -d '\r')
    [ -n "$url" ] || { echo "rex: no immutable Link header" >&2; exit 1; }
    sed -i "/^\[inputs.rex\]/,/^\$/s|^url = .*|url = \"$url\"|" .tack/pins.toml
    tack update rex

# Start the Obsidian Xvfb system services (xvfb + obsidian-xvfb) on polarvortex
start-obsidian-xvfb:
    systemctl start xvfb.service obsidian-xvfb.service

# Add a neovim plugin to the tack `neovim` group (tracks the branch if given, else v* release tags)
new-nvim-plugin start_opt user repo branch='':
    #!/bin/sh
    set -eu
    case "{{start_opt}}" in start|opt) ;; *) echo "start_opt must be start or opt" >&2; exit 1;; esac
    if [ -n "{{branch}}" ]; then
        src='url = "gh:{{user}}/{{repo}}/{{branch}}"'
    else
        src='url = "gh:{{user}}/{{repo}}"
    tag = "v{version}"'
    fi
    printf '\n[inputs.neovim."%s"]\n%s\n' "{{repo}}" "$src" >> .tack/pins.toml
    tack update "{{repo}}"
    if [ "{{start_opt}}" = start ]; then
        echo "add \"{{repo}}\" to startNames in packages/neovim/plugins.nix" >&2
    fi
    NEW_VERSION=$(jq -r '."{{repo}}" | .tag // .rev[0:8]' .tack/pins.lock.json)
    git commit -am "chore(pin/new): {{repo}}: init @ $NEW_VERSION"

# Build and switch polarbear (this machine)
switch:
    nh os switch -f . nixosConfigurations.polarbear

# Build locally and deploy polarvortex over SSH
deploy-polarvortex:
    nh os switch -f . nixosConfigurations.polarvortex --target-host polar@polarvortex --elevation-strategy passwordless -v
deploy-greyhavens:
    nh os switch -f . nixosConfigurations.greyhavens --target-host polar@greyhavens --elevation-strategy passwordless -v

# Evaluate a NixOS system without building it (catches eval errors)
eval host:
    nix eval --raw -f . nixosConfigurations.{{host}}.config.system.build.toplevel.drvPath
    @echo

# Evaluate every NixOS system in the flake
eval-all:
    #!/bin/sh
    set -eu
    for host in $(nix eval --json -f . nixosConfigurations --apply builtins.attrNames | jq -r '.[]'); do
        echo "== $host"
        just eval "$host"
    done
