# The Gradle fixes NixOS needs for robot projects, kept out of ~/.gradle (where
# they would apply to every Gradle build on the machine). Returns a shellHook
# that points GRADLE_USER_HOME at a private Gradle home holding them.
#
# Downloads are shared with ~/.gradle through links, and the user's own
# gradle.properties and init scripts still apply.
{ lib, buildEnv, writeText, writeShellScript, coreutils
, libglvnd, mesa, libx11, libxcb, libxcursor, libxext, libxi, libxinerama, libxrandr, libxrender, libxxf86vm
}:
let
  # What GLFW (inside the simulator GUI, halsim_gui) dlopen()s.
  guiLibs = buildEnv {
    name = "wpilib-sim-gui-libs";
    paths = map lib.getLib [
      libglvnd mesa libx11 libxcb libxcursor libxext libxi libxinerama libxrandr libxrender libxxf86vm
    ];
    pathsToLink = [ "/lib" ];
  };

  # halsim_gui dlopen()s the GL and X11 libraries itself, and that only searches
  # LD_LIBRARY_PATH - which GradleRIO sets to the project's extracted JNI
  # directory (Java) or install directory (C++) alone. So the libraries are
  # linked into those directories. It has to be redone whenever Gradle extracts
  # or installs again, as that deletes everything it didn't put there itself.
  initScript = writeText "wpilib-nixos-sim-gui.gradle" ''
    def guiLibDir = new File("${guiLibs}/lib")
    def guiLibPattern = ~/lib(GL|GLX|GLdispatch|EGL|X11|X11-xcb|Xcursor|Xext|Xi|Xinerama|Xrandr|Xrender|Xxf86vm)[._].*/

    def linkGuiLibs = { File outDir ->
        if (!guiLibDir.isDirectory() || !outDir.isDirectory()) return
        guiLibDir.listFiles().findAll { it.name ==~ guiLibPattern }.each { src ->
            new File(outDir, src.name).toPath().with { link ->
                java.nio.file.Files.deleteIfExists(link)
                java.nio.file.Files.createSymbolicLink(link, src.toPath())
            }
        }
    }

    allprojects {
        // Java: the JNI directory.
        tasks.matching { it.name == "extractReleaseNative" || it.name == "extractDebugNative" }.configureEach { t ->
            doLast {
                linkGuiLibs(t.name == "extractReleaseNative" ? new File(buildDir, "jni/release") : new File(buildDir, "jni/debug"))
            }
        }
        // C++: <install dir>/lib.
        tasks.withType(org.gradle.nativeplatform.tasks.InstallExecutable).matching { it.name.contains("x86-64") }.configureEach { t ->
            doLast {
                linkGuiLibs(new File(t.installDirectory.get().asFile, "lib"))
            }
        }
    }
  '';

  # Prints the Gradle home's path after bringing it up to date.
  setup = writeShellScript "wpilib-gradle-home" ''
    set -eu
    PATH=${coreutils}/bin
    user=$HOME/.gradle
    home=''${XDG_DATA_HOME:-$HOME/.local/share}/wpilib-launcher/gradle
    mkdir -p "$home/init.d"
    # "cache", "permwrapper" and "toolchains" are WPILib's.
    for dir in cache caches jdks permwrapper toolchains wrapper; do
      mkdir -p "$user/$dir"
      ln -sfn "$user/$dir" "$home/$dir"
    done
    {
      # Gradle only looks for JDKs in conventional places, never the Nix store.
      echo "org.gradle.java.installations.fromEnv=JAVA_HOME"
      if [ -f "$user/gradle.properties" ]; then cat "$user/gradle.properties"; fi
    } >"$home/gradle.properties.$$"
    mv "$home/gradle.properties.$$" "$home/gradle.properties"
    for link in "$home"/init.d/*; do
      if [ -L "$link" ]; then rm -f "$link"; fi
    done
    for script in "$user"/init.d/*; do
      if [ -f "$script" ]; then ln -sfn "$script" "$home/init.d/''${script##*/}"; fi
    done
    ln -sfn ${initScript} "$home/init.d/wpilib-nixos-sim-gui.gradle"
    echo "$home"
  '';
in
''
  export GRADLE_USER_HOME="$(${setup})"
  # Prebuilt WPILib tools started from here (through nix-ld) need them as well.
  export NIX_LD_LIBRARY_PATH="${guiLibs}/lib:''${NIX_LD_LIBRARY_PATH:-/run/current-system/sw/share/nix-ld/lib}"
''
