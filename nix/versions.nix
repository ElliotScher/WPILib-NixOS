# nix/versions.json, plus which version system-wide tools default to.
{ lib }:
let
  versions = builtins.fromJSON (builtins.readFile ./versions.json);
  isPrerelease = version: builtins.match ".*-(alpha|beta|rc).*" version != null;
  releases = builtins.sort (a: b: builtins.compareVersions a b < 0)
    (lib.filter (version: !isPrerelease version) (lib.attrNames versions));
in
{
  inherit versions;
  # The newest full release: what a team competes with.
  defaultToolsVersion = lib.last releases;
  # "2027.1-1.0-beta" -> "2027_1-1_0-beta", for flake attribute names.
  attrName = lib.replaceStrings [ "." ] [ "_" ];
}
