# Neovim plugins from the tack `neovim` group, as { start, opt } attrsets of
# name -> plugin. Add one with `just new-nvim-plugin <start|opt> <owner> <repo>`.
let
  pins = import ../../.tack;
  inherit (builtins) attrNames filter listToAttrs map substring;

  # Loaded at startup; every other plugin in the group is lazy-loaded via lz.n.
  startNames = [
    "lz.n"
    "nvim-treesitter"
    "plenary.nvim"
    "teide.nvim"
    "tokyonight.nvim"
    "which-key.nvim"
  ];

  names = filter (n: pins._meta.${n}.group or null == "neovim") (attrNames pins._meta);
  toPlugin = name: let
    version = substring 0 8 pins._meta.${name}.rev;
  in {
    inherit name;
    value = {
      pname = name;
      inherit version;
      name = "${name}-${version}";
      vimPlugin = true;
      outPath = pins.${name};
    };
  };
  pick = pred: listToAttrs (map toPlugin (filter pred names));
in {
  start = pick (n: builtins.elem n startNames);
  opt = pick (n: !builtins.elem n startNames);
}
