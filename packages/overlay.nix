lib: config: inputs': self: let
  inherit
    (builtins)
    mapAttrs
    readDir
    ;

  sources = import ../.tack;

  overlayAuto = final: _prev: (
    readDir ./.
    |> lib.filterAttrs (_: value: value == "directory")
    # Exclude neovim - it's now a config directory for wrapper modules, not a package
    |> lib.filterAttrs (name: _: name != "neovim")
    |> mapAttrs (
      name: _:
        final.callPackage ./${name} {
        }
    )
  );

  # Import neovim-nightly overlay first to get the neovim package
  overlayNeovimNightly = import sources.neovim-nightly;

  overlayMisc = final: prev: rec {
    # nix-index = let
    #   imported = import sources.nix-index-database {pkgs = final;};
    # in
    #   imported.nix-index-with-db;

    luarc-json = let
      plugins = import ./neovim/plugins.nix;
      pinned-start-plugins = builtins.attrValues plugins.start;
      pinned-opt-plugins = builtins.attrValues (
        {
          "blink.cmp" = final.blink-cmp;
        }
        // plugins.opt
      );
    in
      final.mk-luarc-json {
        nvim = final.neovim-polar;
        plugins = pinned-start-plugins ++ pinned-opt-plugins;
      };

    maid = (import sources.nix-maid) final ../modules/maid;
    unstable = import sources.nixpkgs-unstable {
      system = prev.stdenv.hostPlatform.system;
      inherit config;
    };

    # zizmor needs a newer rustc than stable nixpkgs ships
    inherit (final.unstable) zizmor;

    bun2nix = inputs'.bun2nix.packages.default;
    claude-code = inputs'.llm-agents.packages.claude-code;

    morgen-mcp = inputs'.MorgenMCP.packages.default;

    # ideaverse librarian CLI (private forge repo); its vault skill is aios/skills/librarian.md.
    librarian = inputs'.ideaverse-librarian.packages.default;

    # Local markdown search (BM25/vector/rerank); index and models in ~/.cache/qmd.
    qmd = inputs'.qmd.packages.default;

  };
in
  lib.composeManyExtensions [
    overlayAuto
    overlayMisc
  ]
