#!/usr/bin/env bash
# Update nix-config's npins pins and neovim plugin pins; write a commit
# message listing what changed to $1. Exits 0 with no file if nothing changed.
set -euo pipefail
msg_file=$1

lockfiles=(npins/sources.json packages/neovim/start.json packages/neovim/opt.json)
revs() { jq -r '.pins | to_entries[] | "\(.key) \(.value.revision // .value.version // "unknown")"' "$1" | sort; }

for f in "${lockfiles[@]}"; do revs "$f" > "/tmp/before-${f//\//_}"; done

# Pins fetched over ssh from this forge need credentials the job token
# doesn't carry (it only reads this repo); bump those by hand.
mapfile -t pins < <(jq -r '.pins | to_entries[] | select((.value.repository.url // "") | startswith("ssh://") | not) | .key' npins/sources.json)
npins update "${pins[@]}"
npins --lock-file packages/neovim/start.json update
npins --lock-file packages/neovim/opt.json update

# rex: npins can't follow its Link rel="immutable" header, so re-pin manually
rex_url=$(curl -fsSI https://pkgs.superlogical.com/rex/nix/preview.tar.gz \
  | sed -n 's/^link: <\([^>]*\)>; *rel="immutable".*/\1/Ip' | tr -d '\r')
if [ -n "$rex_url" ]; then
  npins add tarball --name rex "$rex_url"
else
  echo "rex: no immutable Link header, skipping" >&2
fi

if git diff --quiet -- "${lockfiles[@]}"; then
  echo "No pin updates"
  exit 0
fi

{
  echo "chore: update pins"
  for f in "${lockfiles[@]}"; do
    changes=$(join <(cat "/tmp/before-${f//\//_}") <(revs "$f") \
      | awk '$2 != $3 { printf "  %s: %.8s -> %.8s\n", $1, $2, $3 }')
    [ -n "$changes" ] && printf '\n%s:\n%s\n' "$f" "$changes"
  done
} > "$msg_file"
cat "$msg_file"
