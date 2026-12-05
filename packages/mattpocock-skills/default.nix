{
  stdenv,
  lib,
}: let
  sources = import ../../.tack;
in
  stdenv.mkDerivation {
    pname = "mattpocock-skills";
    version = sources._meta.mattpocock-skills.rev;

    src = sources.mattpocock-skills;

    dontBuild = true;

    installPhase = ''
      runHook preInstall
      cp -r . $out
      runHook postInstall
    '';

    meta = {
      description = "Skills for Real Engineers - Claude Code skills from mattpocock";
      homepage = "https://github.com/mattpocock/skills";
      license = lib.licenses.mit;
    };
  }
