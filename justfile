

dump-gnome:
    dconf dump /org/gnome/ > misc/dconf-gnome

# Update only private git.polarmutex.dev npins inputs
update-private:
    @echo "Updating private git.polarmutex.dev inputs..."
    npins update monolisa-font-flake beancount-repo
    @echo "✅ Private inputs updated"

# Update all public npins inputs (excludes private git.polarmutex.dev inputs)
update-public:
    @echo "Updating public npins inputs..."
    npins update $(jq -r '.pins | keys[] | select(. != "monolisa-font-flake" and . != "beancount-repo")' npins/sources.json)
    just update-rex
    @echo "✅ Public inputs updated"

# Update all npins inputs (both public and private)
update-all:
    @echo "Updating all npins inputs..."
    npins update
    just update-rex
    @echo "✅ All inputs updated"

# Re-pin rex to the newest preview release (npins can't follow its Link rel="immutable" header)
update-rex:
    #!/bin/sh
    set -eu
    url=$(curl -fsSI https://pkgs.superlogical.com/rex/nix/preview.tar.gz \
      | sed -n 's/^link: <\([^>]*\)>; *rel="immutable".*/\1/Ip' | tr -d '\r')
    [ -n "$url" ] || { echo "rex: no immutable Link header" >&2; exit 1; }
    npins add tarball --name rex "$url"

# Start the Obsidian Xvfb system services (xvfb + obsidian-xvfb) on polarvortex
start-obsidian-xvfb:
    systemctl start xvfb.service obsidian-xvfb.service

# Add a new neovim plugin. If branch is not specified, tracks releases (or default branch if no releases).
new-nvim-plugin start_opt user repo branch='':
    #!/bin/sh
    if [ -n "{{branch}}" ]; then
        npins --lock-file ./packages/neovim/{{start_opt}}.json add --name {{repo}} github {{user}} {{repo}} --branch {{branch}}
    else
        npins --lock-file ./packages/neovim/{{start_opt}}.json add --name {{repo}} github {{user}} {{repo}}
    fi
    NEW_VERSION=$(jq -rcn 'inputs | .pins | .[] | select(.repository.repo == "{{repo}}" ) | if .version != null then .version else .revision[0:8] end' packages/neovim/{{start_opt}}.json)
    git commit -am "chore(pin/new): {{repo}}: init @ $NEW_VERSION"

# Build locally and deploy polarvortex over SSH
deploy-polarvortex:
    nh os switch . --hostname polarvortex --target-host polar@polarvortex --elevation-strategy passwordless -v
deploy-greyhavens:
    nh os switch . --hostname greyhavens --target-host polar@greyhavens --elevation-strategy passwordless -v

# Evaluate a NixOS system without building it (catches eval errors)
eval host:
    nix eval --raw .#nixosConfigurations.{{host}}.config.system.build.toplevel.drvPath
    @echo

# Evaluate every NixOS system in the flake
eval-all:
    #!/bin/sh
    set -eu
    for host in $(nix eval --json .#nixosConfigurations --apply builtins.attrNames | jq -r '.[]'); do
        echo "== $host"
        just eval "$host"
    done
