# npins pins for this repo plus those owned by nix-packages (nixpkgs, etc.).
# Sharing its pins means both repos evaluate identical derivations, so the
# packages nix-packages CI pushes to cachix are substituted here, not rebuilt.
let
  local = import ./npins;
  shared = import "${local.nix-packages}/npins";
  overlap = builtins.filter (n: n != "__functor") (builtins.attrNames (builtins.intersectAttrs local shared));
in
  assert overlap == [] || throw "pins owned by nix-packages must not be pinned here: ${toString overlap}";
    shared // local
