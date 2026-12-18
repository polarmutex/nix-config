{
  lib,
  buildGo127Module,
  fetchFromGitHub,
}:
buildGo127Module rec {
  pname = "github-mcp-server";
  version = "2.4.1";

  src = fetchFromGitHub {
    owner = "github";
    repo = "github-mcp-server";
    rev = "v${version}";
    hash = "sha256-AxHCJ5JfZaD2qWCcBj5IkBCYEhLP8DijbRDEH4zZsWc=";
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
