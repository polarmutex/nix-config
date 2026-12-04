{
  stdenv,
  lib,
  fetchzip,
  nodejs,
}:
# Honcho's Claude Code plugin, as its marketplace installs it: the npm release,
# whose hooks and MCP server are prebuilt self-contained bundles run by node.
stdenv.mkDerivation (finalAttrs: {
  pname = "claude-honcho";
  version = "0.4.1";

  src = fetchzip {
    url = "https://registry.npmjs.org/@honcho-ai/claude-honcho/-/claude-honcho-${finalAttrs.version}.tgz";
    hash = "sha256-UuAOGhVx54VHcRClKy3BMf2K6c9KLpeFWBohLlmFFC8=";
  };

  dontBuild = true;

  # Run with nix's node rather than whatever's on PATH.
  installPhase = ''
    runHook preInstall
    cp -r . $out
    substituteInPlace $out/hooks/hooks.json \
      --replace-fail '"node \"' '"${lib.getExe nodejs} \"'
    substituteInPlace $out/mcp-servers.json \
      --replace-fail '"command": "node"' '"command": "${lib.getExe nodejs}"'
    runHook postInstall
  '';

  meta = {
    description = "Persistent memory for Claude Code sessions using Honcho";
    homepage = "https://github.com/plastic-labs/claude-honcho";
    license = lib.licenses.mit;
  };
})
