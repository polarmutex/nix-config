{
  lib,
  inputs,
  ...
}: {
  perSystem = {
    pkgs,
    system,
    inputs',
    self',
    ...
  }: {
    _module.args.pkgs = let
      sources = import ../.tack;

      # Overlay to add wrapper packages to pkgs
      wrappersOverlay = final: prev: {
        ghostty-polar = self'.packages.ghostty-polar;
        git-polar = self'.packages.git-polar;
        fish-polar = self'.packages.fish-polar;
        neovim-polar = self'.packages.neovim-polar;
        claude-code-polar = self'.packages.claude-code-polar;
        claude-code-daily-log = self'.packages.claude-code-daily-log;
        obsidian-polar = self'.packages.obsidian-polar;
      };
    in
      import sources.nixpkgs rec {
        localSystem = system;
        config = {
          allowInsecurePredicate = pkg: let
            pname = lib.getName pkg;
            byName = builtins.elem pname [
              # "gradle"
              # "nix"
              "pnpm"
              "firefox-esr-140-bin-unwrapped"
            ];
          in
            if byName
            then lib.warn "Allowing insecure package: ${pname}" true
            else false;

          allowUnfreePredicate = pkg: lib.warn "Allowing unfree package: ${lib.getName pkg}" true;
        };
        overlays = [
          (import ./overlay.nix lib config inputs' self')
          inputs.gen-luarc.overlays.default
          wrappersOverlay
        ];
      };

    packages = {
      inherit (pkgs) _1password-cli;
      inherit (pkgs) _1password-gui;
      inherit (pkgs) blink-cmp;
      inherit (pkgs) brave;
      inherit (pkgs) ccusage;
      inherit (pkgs) claude-usage-monitor;
      inherit (pkgs) context7-mcp;
      inherit (pkgs) flippertools;
      # Don't inherit wrappers here - they're added to pkgs via wrappersOverlay
      # and are auto-exposed as packages by nix-wrapper-modules
      inherit (pkgs) github-mcp;
      # Same derivations the hosts use (greyhavens service, polarbear desktop),
      # exposed so CI pushes them to cachix; there is no upstream cache.
      hermes-agent = inputs'.hermes-agent.packages.default;
      hermes-desktop = inputs'.hermes-agent.packages.desktop;
      inherit (pkgs) morgen-mcp;
      inherit (pkgs) mcp-nixos;
      inherit (pkgs) mcp-remote;
      inherit (pkgs) morgen;
      neovim = self'.packages.neovim-polar;
      inherit (pkgs) claude-plugins-telegram;
      # paperclip: not exposed; it needs pnpm 9, which 26.11 removed (upstream still pins 9.15.4).
      inherit (pkgs) mattpocock-skills;
      inherit (pkgs) obsidian-skills;
      inherit (pkgs) tsm;
      inherit (pkgs) unifi-network-mcp;
      inherit (pkgs.unstable) obsidian;
      inherit (pkgs.unstable) ollama;
      inherit (pkgs.unstable) ollama-cuda;
      inherit (pkgs.unstable) zotero;
      inherit (pkgs) whisper-dictation;
      whisper-dictation-cuda = pkgs.whisper-dictation.override {cudaSupport = true;};
      whisper-cpp-cuda = pkgs.whisper-cpp.override {cudaSupport = true;};
      inherit (pkgs) ungoogled-chromium;
      inherit (pkgs) zizmor;
      inherit (pkgs) wezterm;
      inherit (pkgs.unstable) zed-editor;
      profile = inputs.flakey-profile.lib.mkProfile {
        inherit pkgs;
        # Specifies things to pin in the flake registry and in NIX_PATH.
        pinned = {nixpkgs = toString inputs.nixpkgs;};
        paths = with pkgs;
        with inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}; let
          #   findWrapperPackage = packageAttr:
          #   # NixGL has wrapper packages in different places depending on how you
          #   # access it. We want HM configuration to be the same, regardless of how
          #   # NixGL is imported.
          #   #
          #   # First, let's see if we have a flake.
          #     if builtins.hasAttr pkgs.stdenv.hostPlatform.system inputs.nixgl.packages
          #     then inputs.nixgl.packages.${pkgs.stdenv.hostPlatform.system}.${packageAttr}
          #     else
          #       # Next, let's see if we have a channel.
          #       if builtins.hasAttr packageAttr inputs.nixgL.packages
          #       then inputs.nixgl.packages.${packageAttr}
          #       else
          #         # Lastly, with channels, some wrappers are grouped under "auto".
          #         if builtins.hasAttr "auto" inputs.nixgl.packages
          #         then inputs.nixgl.packages.auto.${packageAttr}
          #         else throw "Incompatible NixGL package layout";
          #
          #   getWrapperExe = vendor: let
          #     glPackage = findWrapperPackage "nixGL${vendor}";
          #     glExe = lib.getExe glPackage;
          #     vulkanPackage = findWrapperPackage "nixVulkan${vendor}";
          #     vulkanExe =
          #       # if cfg.vulkan.enable
          #       # then
          #       lib.getExe vulkanPackage
          #       # else ""
          #       ;
          #   in "${glExe} ${vulkanExe}";
          #   makePackageWrapper = vendor: environment: pkg:
          #     if builtins.isNull inputs.nixgl.packages
          #     then pkg
          #     else
          #       # Wrap the package's binaries with nixGL, while preserving the rest of
          #       # the outputs and derivation attributes.
          #       (pkg.overrideAttrs (old: {
          #         name = "nixGL-${pkg.name}";
          #
          #         # Make sure this is false for the wrapper derivation, so nix doesn't expect
          #         # a new debug output to be produced. We won't be producing any debug info
          #         # for the original package.
          #         separateDebugInfo = false;
          #         nativeBuildInputs = old.nativeBuildInputs or [] ++ [pkgs.makeWrapper];
          #         buildCommand = let
          #           # We need an intermediate wrapper package because makeWrapper
          #           # requires a single executable as the wrapper.
          #           combinedWrapperPkg = pkgs.writeShellScriptBin "nixGLCombinedWrapper-${vendor}" ''
          #             exec ${getWrapperExe vendor} "$@"
          #           '';
          #         in ''
          #           set -eo pipefail
          #
          #           ${
          #             # Heavily inspired by https://stackoverflow.com/a/68523368/6259505
          #             lib.concatStringsSep "\n" (
          #               map (outputName: ''
          #                 echo "Copying output ${outputName}"
          #                 set -x
          #                 cp -rs --no-preserve=mode "${pkg.${outputName}}" "''$${outputName}"
          #                 set +x
          #               '') (old.outputs or ["out"])
          #             )
          #           }
          #
          #           rm -rf $out/bin/*
          #           shopt -s nullglob # Prevent loop from running if no files
          #           for file in ${pkg.out}/bin/*; do
          #             local prog="$(basename "$file")"
          #             makeWrapper \
          #               "${lib.getExe combinedWrapperPkg}" \
          #               "$out/bin/$prog" \
          #               --argv0 "$prog" \
          #               --add-flags "$file" \
          #               ${lib.concatStringsSep " " (
          #             lib.attrsets.mapAttrsToList (var: val: "--set '${var}' '${val}'") environment
          #           )}
          #           done
          #
          #           # If .desktop files refer to the old package, replace the references
          #           for dsk in "$out/share/applications"/*.desktop ; do
          #             if ! grep -q "${pkg.out}" "$dsk"; then
          #               continue
          #             fi
          #             src="$(readlink "$dsk")"
          #             rm "$dsk"
          #             sed "s|${pkg.out}|$out|g" "$src" > "$dsk"
          #           done
          #
          #           shopt -u nullglob # Revert nullglob back to its normal default state
          #         '';
          #       }))
          #       // {
          #         # When the nixGL-wrapped package is given to a HM module, the module
          #         # might want to override the package arguments, but our wrapper
          #         # wouldn't know what to do with them. So, we rewrite the override
          #         # function to instead forward the arguments to the package's own
          #         # override function.
          #         override = args: makePackageWrapper vendor environment (pkg.override args);
          #       };
        in [
          self'.packages.neovim-polar
          # (makePackageWrapper "Intel" {} (unstable.zed-editor.overrideAttrs {withGles = true;}))
          # (makePackageWrapper "Intel" {} unstable.zed-editor)
          unstable.claude-code
          unstable.lazygit
          unstable.gh
          unstable.glab
          unstable.devpod
          unstable.git
        ];
      };
    };
  };

  #             # All of the typical devcontainers to be used.
  #             devContainers-ubuntu = pkgs.dockerTools.buildLayeredImage {
  #               name = "dev-env";
  #               tag = "latest";
  #               fromImage = pkgs.dockerTools.pullImage {
  #                 imageName = "ubuntu";
  #                 finalImageTag = "22.04";
  #                 imageDigest = "sha256:899ec23064539c814a4dbbf98d4baf0e384e4394ebc8638bea7bbe4cb8ef4e12";
  #                 sha256 = "sha256-+xF/L3xa/nnjrD3qZOcBAxyxxxec2NOsfVUKwUYE57s=";
  #               };
  #               # config.Cmd = ["${rubyEnv}/bin/bundler"];
  #             };
}
