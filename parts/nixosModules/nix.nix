{
  flake.nixosModules.nix = {pkgs, ...}: {
    nix = {
      daemonCPUSchedPolicy = "idle";
      daemonIOSchedClass = "idle";
      settings = {
        allowed-users = ["*"];
        auto-optimise-store = true;
        accept-flake-config = true; # Trust extra-substituters from flakes
        experimental-features = ["nix-command" "flakes" "pipe-operators"];
        substituters = [
          "https://cache.nixos.org"
          "https://nix-community.cachix.org"
          "https://polarmutex.cachix.org"
          "https://cache.nixos-cuda.org"
          # Previously offered via flake.nix nixConfig.
          "https://cosmic.cachix.org"
          "https://zed.cachix.org"
          "https://cache.numtide.com"
        ];
        trusted-users = [
          "root"
          "@wheel"
        ];
        trusted-public-keys = [
          "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
          "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
          "polarmutex.cachix.org-1:kUFH4ftZAlTrKlfFaKfdhKElKnvynBMOg77XRL2pc08="
          "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
          "cosmic.cachix.org-1:Dya9IyXD4xdBehWjrkPv6rtxpmMdRel02smYzA85dPE="
          "zed.cachix.org-1:/pHQ6dpMsAZk2DiP4WCL0p9YDNKWj2Q5FL20bNmw1cU="
          "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
        ];
        # plugin-files = "${pkgs.unstable.nix-plugins}/lib/nix/plugins";
        # plugin-files = "${pkgs.unstable.nix-plugins.overrideAttrs (old: {
        #   patches = [./nix-plugins.patch];
        #   buildInputs = [pkgs.nixVersions.nix_2_28 pkgs.boost];
        # })}/lib/nix/plugins";
        # extra-builtins-file = [../../misc/extra-builtins.nix];
      };
      # nixPath = [
      #   "nixpkgs=${pkgs.path}"
      # ];
    };
  };
}
