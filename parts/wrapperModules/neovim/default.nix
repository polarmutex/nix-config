{
  flake.wrappers.neovim-polar = {
    config,
    pkgs,
    lib,
    wlib,
    ...
  }: let
    sources = import ../../../.tack;

    plugins = import ../../../packages/neovim/plugins.nix;
    startPlugins = builtins.attrValues plugins.start;
    optPlugins = builtins.attrValues plugins.opt;
  in {
    imports = [wlib.wrapperModules.neovim];

    config = {
      binName = "polar";
      settings.aliases = ["nvim"];

      # Use neovim-nightly
      package = let
        pkgsWithNeovim = pkgs.extend (import sources.neovim-nightly);
      in
        # nixpkgs backports neovim/neovim@ec234193 (CVE-2026-152809), which
        # nightly already contains, so the patch fails as already applied.
        # Drop once the nightly overlay filters it too.
        pkgsWithNeovim.neovim.overrideAttrs (oa: {
          patches = builtins.filter (p: !lib.hasInfix "ec234193ef0bec3f17ee133a8bf8f32eaa5ff39b" (toString p)) (oa.patches or []);
        });

      # Lua packages
      settings.nvim_lua_env = lp: [lp.jsregexp];

      # Config directory - points to existing lua config
      settings.config_directory = ../../../packages/neovim;

      # Providers
      hosts.ruby.nvim-host.enable = true;
      hosts.python3.nvim-host.enable = true;
      hosts.node.nvim-host.enable = true;
      hosts.perl.nvim-host.enable = true;

      # Start plugins (tack `neovim` group)
      specs.start-npins = {
        lazy = false;
        data = startPlugins;
      };

      # Treesitter with grammars
      specs.treesitter = {
        lazy = false;
        data = [
          (pkgs.unstable.vimPlugins.nvim-treesitter.withPlugins (p:
            with p; [
              bash
              beancount
              c
              cmake
              comment
              cpp
              csv
              dockerfile
              git_config
              gitcommit
              helm
              html
              java
              json
              lua
              luadoc
              make
              markdown
              nix
              python
              rust
              sql
              tsx
              typescript
              yaml
              zig
            ]))
        ];
      };

      # Opt plugins (tack `neovim` group + blink-cmp)
      specs.opt-npins = {
        lazy = true;
        data = [pkgs.blink-cmp] ++ optPlugins;
      };

      # Extra packages (PATH additions)
      prefixVar = [
        [
          "PATH"
          ":"
          (lib.makeBinPath (builtins.attrValues {
            inherit
              (pkgs)
              deadnix
              statix
              nil
              lua-language-server
              stylua
              ripgrep
              fd
              ;
          }))
        ]
      ];
    };
  };
}
