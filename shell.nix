# `nix-shell` / direnv `use nix`: the dev shell from default.nix.
(import ./. {}).devShells.${builtins.currentSystem}.default
