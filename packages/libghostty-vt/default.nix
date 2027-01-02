# neovim nightly needs libghostty-vt 1.1.0 (see cmake.deps/deps.txt); nixpkgs
# only has 1.0.2. Reuse unstable's package.nix, built with stable pkgs so it
# links against the same glibc as neovim. deps.nix is upstream's
# deps/packages.nix from the vt-1.1.0 tag. Drop once nixpkgs ships >= 1.1.0.
{
  callPackage,
  fetchFromGitHub,
  unstable,
}:
(callPackage "${unstable.path}/pkgs/by-name/li/libghostty-vt/package.nix" {}).overrideAttrs (finalAttrs: _: {
  version = "1.1.0";

  src = fetchFromGitHub {
    owner = "ghostty-org";
    repo = "ghostty";
    tag = "vt-${finalAttrs.version}";
    hash = "sha256-hRDIEARWdJJ46XNc8NIYT7jVFsB8dL/Vsye8zNywfoc=";
  };

  deps = callPackage ./deps.nix {
    name = "${finalAttrs.pname}-cache-${finalAttrs.version}";
  };
})
