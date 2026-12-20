# One shell environment per WPILib version in versions.json: that release's VS
# Code extension, JDK and tools (nix/tools.nix), plus the compiler setup C++
# robot projects need. Each has its tools as `passthru.tools`.
#
# `userSettings` are extra VS Code settings for all of them.
{ pkgs, userSettings ? { } }:
let
  inherit (pkgs) lib;
  versions = builtins.fromJSON (builtins.readFile ./versions.json);
  gradleHook = pkgs.callPackage ./gradle-home.nix { };

  mkWpilibExtension = version: spec:
    pkgs.vscode-utils.buildVscodeExtension {
      pname = "wpilibsuite-vscode-wpilib";
      name = "wpilibsuite-vscode-wpilib-${version}";
      inherit version;
      # Named after the extension's own version, which the beta's differs from.
      src = pkgs.fetchurl { inherit (spec.vscode) url sha256; };
      vscodeExtPublisher = "wpilibsuite";
      vscodeExtName = "vscode-wpilib";
      vscodeExtUniqueId = "wpilibsuite.vscode-wpilib-${version}";
    };

  mkShell = version: spec:
    let
      jdk = pkgs."jdk${toString spec.jdk}";
      tools = import ./tools.nix { inherit pkgs version spec; };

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
      # The tools are downloaded with the rest, so they work offline later too.
      packages = [ jdk tools.all ];
      passthru = { inherit tools; };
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
        # For `wpilib tool` and VS Code's Start Tool.
        WPILIB_TOOLS = tools.all;
        WPILIB_TOOL_NAMES = lib.concatStringsSep " " tools.all.names;
      };
      shellHook = gradleHook;
      # nixpkgs' extra compiler flags (_FORTIFY_SOURCE at -O0) break native-utils'
      # warnings-as-errors C++ debug builds.
      hardeningDisable = [ "all" ];
    };
in
lib.mapAttrs mkShell versions
