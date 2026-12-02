final: prev: let
  sources = import ../sources.nix;
in {
  # nix-index = let
  #   imported = import sources.nix-index-database {pkgs = final;};
  # in
  #   imported.nix-index-with-db;

  luarc-json = let
    npinsToPlugins = input:
      builtins.mapAttrs (_: v: v {pkgs = final;})
      (import ./neovim/npins.nix {inherit input;});
    pinned-start-plugins = builtins.attrValues (npinsToPlugins ./neovim/start.json);
    pinned-opt-plugins = builtins.attrValues (
      {
        "blink.cmp" = final.blink-cmp;
      }
      // npinsToPlugins ./neovim/opt.json
    );
  in
    final.mk-luarc-json {
      nvim = final.neovim-polar;
      plugins = pinned-start-plugins ++ pinned-opt-plugins;
    };

  maid = (import sources.nix-maid) final ../modules/maid;
}
