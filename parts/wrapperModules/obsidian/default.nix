{
  flake.wrappers.obsidian-polar = {
    pkgs,
    lib,
    wlib,
    ...
  }: let
    # Electron 44.11.5 can pass webRequest details with frame undefined, which
    # crashes Obsidian's main process (reads frame.origin). Hold 44.11.4 from the
    # previous nixpkgs-unstable rev until Obsidian or Electron fixes it.
    electron-pinned =
      (import (builtins.fetchTarball {
        url = "https://github.com/nixos/nixpkgs/archive/2786a2a72088ecf32aea5b3ec52099e6a7cff78f.tar.gz";
        sha256 = "sha256-f/VVvxf5RsQgWVhUtefoca5ktVg0DA2bnkMOcmSnozo=";
      }) {inherit (pkgs.stdenv.hostPlatform) system;})
      .electron_44;
  in {
    imports = [wlib.modules.default];

    config = {
      # insider asar needs a newer electron than nixpkgs' default
      package = pkgs.unstable.obsidian.override {electron_43 = electron-pinned;};

      prefixVar = [
        [
          "PATH"
          ":"
          (lib.makeBinPath [
            pkgs.python3
            pkgs.unstable.bun
          ])
        ]
      ];
    };
  };
}
