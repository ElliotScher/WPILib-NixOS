{
  description = "Open, simulate, build and deploy any FRC robot project with any WPILib 2026 or 2027 version on NixOS";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      inherit (nixpkgs) lib;
      # What the prebuilt WPILib desktop libraries and VS Code extensions used
      # here have been tested on.
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        # The C/C++ extension for VS Code.
        config.allowUnfreePredicate = pkg: lib.hasPrefix "vscode-extension-" (lib.getName pkg);
      };
      launcher = import ./nix/launcher.nix { inherit pkgs; };
    in
    {
      packages.${system} = {
        default = launcher;
        wpilib = launcher;
      };

      # The launcher, its app entry and its options, for home-manager.
      homeModules.default = import ./nix/home-module.nix;

      # A shellHook that gives any other dev shell the same Gradle fixes.
      lib.gradleHook = pkgs: pkgs.callPackage ./nix/gradle-home.nix { };

      checks.${system} = {
        launcher = launcher;

        tests = pkgs.runCommand "wpilib-tests" { nativeBuildInputs = [ pkgs.jq ]; } ''
          cp ${./scripts}/*.sh .
          ${pkgs.bash}/bin/bash test-wpilib.sh
          touch $out
        '';
      } // lib.mapAttrs'
        (version: lib.nameValuePair "environment-${lib.replaceStrings [ "." ] [ "_" ] version}")
        launcher.environments;
    };
}
