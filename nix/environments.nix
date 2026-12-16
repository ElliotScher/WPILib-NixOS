# One shell environment per WPILib version in versions.json: that release's VS
# Code extension and JDK, plus the compiler setup C++ robot projects need.
#
# `userSettings` are extra VS Code settings for all of them.
{ pkgs, userSettings ? { } }:
let
  inherit (pkgs) lib;
  versions = builtins.fromJSON (builtins.readFile ./versions.json);
  gradleHook = pkgs.callPackage ./gradle-home.nix { };

  mkWpilibExtension = version: { sha256, ... }:
    pkgs.vscode-utils.buildVscodeExtension {
      pname = "wpilibsuite-vscode-wpilib";
      name = "wpilibsuite-vscode-wpilib-${version}";
      inherit version;
      src = pkgs.fetchurl {
        url = "https://github.com/wpilibsuite/vscode-wpilib/releases/download/v${version}/vscode-wpilib-${version}.vsix";
        inherit sha256;
      };
      vscodeExtPublisher = "wpilibsuite";
      vscodeExtName = "vscode-wpilib";
      vscodeExtUniqueId = "wpilibsuite.vscode-wpilib-${version}";
    };

  mkShell = version: spec:
    let
      jdk = pkgs."jdk${toString spec.jdk}";

      # mkhl.direnv is deliberately missing: a project's .envrc would replace
      # the JDK picked in the launcher.
      extensions = pkgs.buildEnv {
        name = "wpilib-${version}-vscode-extensions";
        paths = [ (mkWpilibExtension version spec) ] ++ (with pkgs.vscode-extensions; [
          github.vscode-pull-request-github
          ms-vscode.cpptools
          redhat.java
          vscjava.vscode-gradle
          vscjava.vscode-java-debug
          vscjava.vscode-java-pack
        ]);
      };

      settings = pkgs.writeText "wpilib-${version}-vscode-settings.json" (builtins.toJSON ({
        # nix develop sets $SHELL to a minimal, non-interactive bash, which VS
        # Code would otherwise use for its terminals.
        "terminal.integrated.profiles.linux".bash.path = "${pkgs.bashInteractive}/bin/bash";
        "terminal.integrated.defaultProfile.linux" = "bash";
      } // userSettings // {
        # The extension is on the marketplace too; without these VS Code would
        # swap the picked version for the newest one.
        "extensions.autoUpdate" = false;
        "extensions.autoCheckUpdates" = false;
        "update.mode" = "none";

        # java.jdt.ls.java.home is deliberately unset. redhat.java needs JDK
        # 25+ for its language server and finds it through JDK_HOME (below),
        # while WPILib's Build/Deploy/Simulate commands would take that setting
        # over $JAVA_HOME - and so run 2026's Gradle on a JDK it can't use.
        "java.configuration.runtimes" = [
          { name = "JavaSE-${toString spec.jdk}"; path = jdk.home; default = true; }
        ];
        # vscode-gradle ignores $JAVA_HOME and would run its daemon on the
        # language server's JDK otherwise.
        "java.import.gradle.java.home" = jdk.home;
      }));
    in
    pkgs.mkShell {
      name = "wpilib-${version}";
      packages = [ jdk ];
      env = {
        # mkShell puts the JDK on PATH but doesn't set this.
        JAVA_HOME = jdk.home;
        # Only for redhat.java; see its settings above.
        JDK_HOME = pkgs.jdk25.home;
        # Colored output even when a VS Code task runs Gradle through a pipe.
        GRADLE_OPTS = "-Dorg.gradle.console=rich";
        WPILIB_EXTENSIONS = "${extensions}/share/vscode/extensions";
        WPILIB_SETTINGS = settings;
        # nix develop's own $SHELL is a minimal, non-interactive bash.
        WPILIB_SHELL = "${pkgs.bashInteractive}/bin/bash";
      };
      shellHook = gradleHook;
      # nixpkgs' extra compiler flags (_FORTIFY_SOURCE at -O0) break native-utils'
      # warnings-as-errors C++ debug builds.
      hardeningDisable = [ "all" ];
    };
in
lib.mapAttrs mkShell versions
