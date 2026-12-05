# Entry point (no flake.nix). Pins live in ./.tack; flake-parts evaluates
# ./parts and ./packages into flake-shaped outputs.
#
#   nh os switch -f . nixosConfigurations.<host>
#   nix-build -A packages.x86_64-linux.<name>
#
# A function so nix-update's file mode (which calls it) works; the CLIs
# auto-call it.
{...}: let
  pins = import ./.tack;
  # Flake pins are flake objects (outputs, outPath, rev, _type = "flake");
  # fetch pins are plain store paths. Drop tack's resolver internals.
  inputs = removeAttrs pins ["__functor" "_meta" "_patched"] // {inherit self;};

  outputs = inputs.flake-parts.lib.mkFlake {
    inherit inputs;
    moduleLocation = ./default.nix;
  } {
    imports = let
      import-tree = import inputs.import-tree;
      wrappers = import inputs.nix-wrapper-modules {};
    in [
      ./packages
      (import-tree ./parts)
      wrappers.flakeModules.wrappers
    ];

    systems = [
      "x86_64-linux"
      "aarch64-linux"
    ];
  };

  # flake-parts reads `self.inputs` to build `inputs'`.
  self = outputs // {inherit inputs;};
in
  self
