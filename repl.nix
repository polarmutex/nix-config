let
  flake = import ./. {};
  nixpkgs = import (import ./.tack).nixpkgs {};
in
  {inherit flake;} // flake // builtins // nixpkgs // nixpkgs.lib // flake.nixosConfigurations
