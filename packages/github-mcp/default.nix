{
  lib,
  buildGo127Module,
  fetchFromGitHub,
}:
buildGo127Module rec {
  pname = "github-mcp-server";
  version = "2.4.2";

  src = fetchFromGitHub {
    owner = "github";
    repo = "github-mcp-server";
    rev = "v${version}";
    hash = "sha256-deyBxvMzIa0Mu1Tb2a8LSWngz1TM8FIn39I2zQYfAuU=";
  };

  vendorHash = "sha256-a7sTFoezv3gCfZJAj6AFYHbiPxPsfdaE81HHZhs8tzI=";

  subPackages = [ "cmd/github-mcp-server" ];

  ldflags = [
    "-s"
    "-w"
  ];

  meta = with lib; {
    description = "MCP server for GitHub API integration";
    homepage = "https://github.com/github/github-mcp-server";
    license = licenses.mit;
    maintainers = [];
    mainProgram = "github-mcp-server";
    platforms = platforms.all;
  };
}
