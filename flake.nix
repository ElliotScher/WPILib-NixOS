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
        # The C/C++ extension for VS Code, and the FIRST Driver Station (only
        # downloaded when it's started).
        config.allowUnfreePredicate = pkg: lib.hasPrefix "vscode-extension-" (lib.getName pkg)
          || lib.getName pkg == "first-driverstation";
      };
      launcher = import ./nix/launcher.nix { inherit pkgs; };
      inherit (import ./nix/versions.nix { inherit lib; }) versions defaultToolsVersion attrName;

      # Every version's tools, by version.
      toolsFor = pkgs': lib.mapAttrs (version: spec: import ./nix/tools.nix { pkgs = pkgs'; inherit version spec; }) versions;
      tools = toolsFor pkgs;
      defaultTools = tools.${defaultToolsVersion};
    in
    {
      packages.${system} = {
        default = launcher;
        wpilib = launcher;
        # The newest release's tools, all together (`tools`) or one by one
        # (`glass`, `sysid`, `advantagescope`...), to install on the system.
        tools = defaultTools.all;
      } // removeAttrs defaultTools [ "all" ]
      // lib.mapAttrs' (version: set: lib.nameValuePair "tools-${attrName version}" set.all) tools;

      # The launcher, its app entry and its options (including the tools), for
      # home-manager.
      homeModules.default = import ./nix/home-module.nix;

      # Controller access for the FIRST Driver Station, for NixOS.
      nixosModules.default = import ./nix/nixos-module.nix;

      # `pkgs.wpilibTools."<version>"`: every version's tools, built with your
      # nixpkgs, e.g. for environment.systemPackages.
      overlays.default = final: _prev: { wpilibTools = toolsFor final; };

      # A shellHook that gives any other dev shell the same Gradle fixes.
      lib.gradleHook = pkgs: pkgs.callPackage ./nix/gradle-home.nix { };

      checks.${system} = {
        launcher = launcher;

        tests = pkgs.runCommand "wpilib-tests" { nativeBuildInputs = [ pkgs.jq ]; } ''
          cp ${./scripts}/*.sh .
          ${pkgs.bash}/bin/bash test-wpilib.sh
          touch $out
        '';

        # autoPatchelf only checks what a tool links to; this checks that every
        # library each prebuilt binary needs is really found.
        tools-libs = pkgs.runCommand "wpilib-tools-libs" { nativeBuildInputs = [ pkgs.file pkgs.glibc.bin ]; } ''
          status=0
          for dir in ${lib.concatMapStringsSep " " (set: lib.concatMapStringsSep " " toString (lib.attrValues set.all.tools)) (lib.attrValues tools)}; do
            [ -d "$dir/libexec" ] || continue # the Java tools
            while IFS= read -r -d "" f; do
              file -b "$f" | grep -q '^ELF' || continue
              # Elastic's Dart-on-JVM bridge, which Elastic doesn't use.
              missing=$(ldd "$f" 2>&1 | grep '=> not found' | grep -v libjvm.so || true)
              if [ -n "$missing" ]; then echo "$f:"; echo "$missing"; status=1; fi
            done < <(find "$dir/libexec" -type f -print0)
          done
          [ "$status" = 0 ] && touch $out
        '';
      } // lib.mapAttrs'
        (version: lib.nameValuePair "environment-${attrName version}")
        launcher.environments;
    };
}
