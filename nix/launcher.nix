# The `wpilib` command: picks a robot project, WPILib version and action, then
# runs it inside that version's environment.
#
# searchRoot: where the picker looks for projects ("$HOME" is expanded).
# vscodeSettings: extra VS Code settings for every version.
{ pkgs, searchRoot ? "$HOME", vscodeSettings ? { } }:
let
  inherit (pkgs) lib;
  environments = import ./environments.nix { inherit pkgs; userSettings = vscodeSettings; };

  # VERSION<tab>DERIVATION. Only the recipes become part of this package; an
  # environment itself is downloaded when it's first used, by its derivation, so
  # that takes no flake evaluation and uses exactly the nixpkgs this was built
  # with.
  environmentTable = pkgs.writeText "wpilib-environments" (lib.concatLines (lib.mapAttrsToList
    (version: env: "${version}\t${builtins.unsafeDiscardOutputDependency env.drvPath}")
    environments));

  # VERSION<tab>COMMAND<tab>DERIVATION of every version's tools, likewise: a
  # tool started on its own (`wpilib tool`) downloads only itself. One that
  # nixpkgs' config doesn't allow (the unfree Driver Station) is "unfree:NAME".
  toolTable = pkgs.writeText "wpilib-tools" (lib.concatLines (lib.concatLists (lib.mapAttrsToList
    (version: env: lib.mapAttrsToList
      (command: tool: "${version}\t${command}\t${
        if tool.meta.available then builtins.unsafeDiscardOutputDependency tool.drvPath
        else "unfree:${lib.getName tool}"}")
      (removeAttrs env.tools [ "all" ]))
    environments)));
in
pkgs.writeShellApplication {
  name = "wpilib";
  runtimeInputs = with pkgs; [ coreutils findutils gnused gnugrep jq zenity nix gnome-console ];
  text = ''
    WPILIB_LIB=${../scripts/wpilib-lib.sh}
    WPILIB_VERSIONS=${./versions.json}
    WPILIB_ENVIRONMENTS=${environmentTable}
    WPILIB_TOOL_TABLE=${toolTable}
    WPILIB_SEARCH_ROOT="''${WPILIB_SEARCH_ROOT:-${searchRoot}}"
  '' + builtins.readFile ../scripts/wpilib.sh;
  # tools: every version's, as nix/tools.nix makes them.
  passthru = { inherit environments; tools = lib.mapAttrs (_: env: env.tools) environments; };
  meta = {
    description = "Open, simulate, build or deploy a robot project with any WPILib 2026 or 2027 version";
    license = lib.licenses.mit;
    mainProgram = "wpilib";
    platforms = [ "x86_64-linux" ];
  };
}
