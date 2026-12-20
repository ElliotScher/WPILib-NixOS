# The tools of one WPILib release, as its installer ships them: WPILib's own
# (Glass, SysId, ... and for 2026 also Shuffleboard and the other Java tools)
# at the release's version, and the AdvantageScope and Elastic it bundles.
#
# Returns one package per tool, named by its command (`glass`, `sysid`, ...),
# and `all`: every one of them, with their desktop entries.
#
# Like frc-nix's packages, but made from the exact artifacts named in
# nix/versions.json for this version, rather than for one version only.
{ pkgs, version, spec }:
let
  inherit (pkgs) lib;
  guiLibs = pkgs.callPackage ./gui-libs.nix { };
  jdk = pkgs."jdk${toString spec.jdk}";

  # Pinned once; they don't change between releases.
  icon = name: hash: pkgs.fetchurl { inherit name hash; url = "https://raw.githubusercontent.com/${iconPaths.${name}}"; };
  iconPaths = {
    "glass.png" = "wpilibsuite/allwpilib/v2026.2.1/glass/src/app/native/resources/glass-512.png";
    "outlineviewer.png" = "wpilibsuite/allwpilib/v2026.2.1/outlineviewer/src/main/native/resources/ov-512.png";
    "datalogtool.png" = "wpilibsuite/allwpilib/v2026.2.1/datalogtool/src/main/native/resources/dlt-512.png";
    "sysid.png" = "wpilibsuite/allwpilib/v2026.2.1/sysid/src/main/native/resources/sysid-512.png";
    "wpical.png" = "wpilibsuite/allwpilib/v2026.2.1/wpical/src/main/native/resources/wpical-512.png";
    "roborioteamnumbersetter.png" = "wpilibsuite/allwpilib/v2026.2.1/roborioteamnumbersetter/src/main/native/resources/rtns-512.png";
    "advantagescope.png" = "Mechanical-Advantage/AdvantageScope/v27.0.0-beta-1/icons/app/app-icons-linux/512x512.png";
    "elastic.png" = "Gold872/elastic_dashboard/v2027.0.0-beta1/assets/logos/logo.png";
    "wpilib.svg" = "wpilibsuite/vscode-wpilib/v2026.2.1/vscode-wpilib/resources/wpilib-icon.svg";
  };
  icons = {
    glass = icon "glass.png" "sha256-u0bQd95U6zLvNS6KGbVezdoLIJ+eWGnebiEkkagbnEo=";
    outlineviewer = icon "outlineviewer.png" "sha256-dxiPnMGmwXaaFvGgfW8or4KXF8vnn0luiXJfDOkXpj4=";
    datalogtool = icon "datalogtool.png" "sha256-YpjAAl2jOT5T/QjwCHf988vIXVBPO06Qt7kNT0l1CgU=";
    sysid = icon "sysid.png" "sha256-sPMkAMANuWnMepHNvGC7iI+d+Hs5w7o+Ksjj3t91Jr8=";
    wpical = icon "wpical.png" "sha256-he2iz6eE90gM24/tK0i45SB5S4w/Ak5jJIfChrd6iWA=";
    roborioteamnumbersetter = icon "roborioteamnumbersetter.png" "sha256-UlAJpb44G4//z9zMOUm6FX90Vb1x2piL8XKGnhNg8XM=";
    advantagescope = icon "advantagescope.png" "sha256-zkjro7KUEBIdXmec3FsmMCBV8vGW2kEm9gT9S+g4n6A=";
    elastic = icon "elastic.png" "sha256-DKiBG/dC4SV9ywtZbxOMKCAWIOUcomNPUoNlhdzYk54=";
  };
  wpilibIcon = icon "wpilib.svg" "sha256-dXIMaIXfRo22jYDTVjZvyn3Q/G7rPOVq0pM4eS/LfaE=";

  descriptions = {
    Glass = "Dashboard and robot data visualization";
    OutlineViewer = "NetworkTables browser";
    DataLogTool = "Download and convert robot data logs";
    SysId = "System identification for robot mechanisms";
    wpical = "AprilTag field calibration";
    roboRIOTeamNumberSetter = "Set a roboRIO's team number";
    Shuffleboard = "Robot dashboard";
    SmartDashboard = "Robot dashboard (legacy)";
    PathWeaver = "Autonomous path planning";
    RobotBuilder = "Generate robot projects from a description";
    AdvantageScope = "Robot telemetry and log viewer";
    Elastic = "Robot dashboard";
  };

  # A desktop entry per tool; the version is in the name, as several
  # versions' tools can be installed at once.
  desktopItem = name: command: iconFile: pkgs.makeDesktopItem {
    name = "wpilib-${version}-${command}";
    desktopName = "${name} (WPILib ${version})";
    genericName = descriptions.${name} or name;
    comment = "${descriptions.${name} or name}, from WPILib ${version}";
    exec = "${command} %F";
    icon = iconFile;
    categories = [ "Development" ];
    startupWMClass = command;
  };

  meta = name: tool: {
    description = "${name} ${tool.version}, from WPILib ${version}";
    homepage = "https://docs.wpilib.org";
    mainProgram = lib.toLower name;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };

  fetch = name: tool: pkgs.fetchurl {
    inherit (tool) url sha256;
    # Every version's file has the same name otherwise.
    name = "${lib.toLower name}-${tool.version}-${baseNameOf tool.url}";
  };

  # What the SDL inside WPILib's 2027 C++ tools may dlopen(), as listed in their
  # ELF dlopen notes; autoPatchelf adds the ones it finds to their RUNPATH.
  sdlLibs = with pkgs; [
    libGL libglvnd alsa-lib libdecor pipewire libpulseaudio libjack2 libusb1 vulkan-loader wayland
    libx11 libxcursor libxext libxfixes libxi libxkbcommon libxrandr libxscrnsaver libxtst
    (lib.getLib systemd)
  ];
  # Optional to SDL, and not in nixpkgs or not wanted here.
  sdlIgnored = [ "libGLES_CM.so.1" "libsteam_api.so" "libsndio.so.7" ];

  # WPILib's C++ tools: one executable each, which dlopen()s OpenGL and X11 and
  # opens file dialogs with zenity.
  native = name: tool:
    let command = lib.toLower name; in
    pkgs.stdenv.mkDerivation {
      pname = command;
      inherit (tool) version;
      src = fetch name tool;
      nativeBuildInputs = with pkgs; [ unzip autoPatchelfHook makeWrapper copyDesktopItems ];
      buildInputs = [ pkgs.stdenv.cc.cc.lib ] ++ sdlLibs
        # wpical: OpenCV's LAPACK; the team number setter: mDNS.
        ++ lib.optional (name == "wpical") pkgs.gfortran.cc.lib
        ++ lib.optional (name == "roboRIOTeamNumberSetter") pkgs.avahi;
      autoPatchelfIgnoreMissingDeps = sdlIgnored;
      sourceRoot = ".";
      installPhase = ''
        runHook preInstall
        install -Dm755 linux/x86-64/${command} $out/libexec/${command}
        makeWrapper $out/libexec/${command} $out/bin/${command} \
          --prefix LD_LIBRARY_PATH : ${guiLibs}/lib \
          --prefix PATH : ${lib.makeBinPath [ pkgs.zenity ]}
        install -Dm644 ${icons.${command}} $out/share/icons/hicolor/512x512/apps/wpilib-${command}.png
        runHook postInstall
      '';
      desktopItems = [ (desktopItem name command "wpilib-${command}") ];
      meta = meta name tool;
    };

  # The 2026 Java tools: a self-contained jar each (JavaFX and WPILib's JNI
  # libraries inside), run on this release's JDK.
  java = name: tool:
    let
      command = lib.toLower name;
      libraries = with pkgs; [ stdenv.cc.cc.lib gtk3 glib pango cairo gdk-pixbuf fontconfig freetype libxtst ffmpeg
        # OpenCV's highgui, for the camera streams. Prebuilt against GTK 2,
        # which nixpkgs marks for removal (and refuses to evaluate) - but
        # nothing here builds against it, it only has to load.
        (gtk2.overrideAttrs (old: { meta = removeAttrs old.meta [ "problems" "broken" ]; }))
      ];
    in
    pkgs.stdenv.mkDerivation {
      pname = command;
      inherit (tool) version;
      src = fetch name tool;
      dontUnpack = true;
      nativeBuildInputs = with pkgs; [ makeWrapper copyDesktopItems ];
      installPhase = ''
        runHook preInstall
        install -Dm644 $src $out/share/java/${command}-${tool.version}.jar
        makeWrapper ${jdk}/bin/java $out/bin/${command} \
          --prefix LD_LIBRARY_PATH : ${guiLibs}/lib:${lib.makeLibraryPath libraries} \
          --prefix XDG_DATA_DIRS : ${pkgs.gtk3}/share/gsettings-schemas/${pkgs.gtk3.name} \
          --add-flags "-jar $out/share/java/${command}-${tool.version}.jar"
        install -Dm644 ${wpilibIcon} $out/share/icons/hicolor/scalable/apps/wpilib-${command}.svg
        runHook postInstall
      '';
      desktopItems = [ (desktopItem name command "wpilib-${command}") ];
      meta = meta name tool // { sourceProvenance = [ lib.sourceTypes.binaryBytecode ]; };
    };

  # AdvantageScope's WPILib build: an Electron app.
  advantagescope = name: tool:
    pkgs.stdenv.mkDerivation {
      pname = "advantagescope";
      inherit (tool) version;
      src = fetch name tool;
      nativeBuildInputs = with pkgs; [ unzip autoPatchelfHook makeWrapper copyDesktopItems ];
      buildInputs = with pkgs; [
        stdenv.cc.cc.lib alsa-lib at-spi2-atk at-spi2-core cairo cups dbus expat glib gtk3 libdrm
        libgbm libxkbcommon nspr nss pango systemd libx11 libxcb libxcomposite libxdamage libxext
        libxfixes libxrandr libxshmfence
      ];
      # Loaded at runtime, not linked.
      runtimeDependencies = with pkgs; [ (lib.getLib systemd) libGL libnotify libpulseaudio ];
      sourceRoot = ".";
      installPhase = ''
        runHook preInstall
        mkdir -p $out/libexec
        cp -r . $out/libexec/advantagescope
        # The setuid sandbox helper can't be setuid in the store.
        rm -f $out/libexec/advantagescope/chrome-sandbox
        makeWrapper $out/libexec/advantagescope/advantagescope-wpilib $out/bin/advantagescope \
          --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [ pkgs.libGL ]} \
          --prefix PATH : ${lib.makeBinPath [ pkgs.xdg-utils ]} \
          --add-flags "\''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations}}"
        install -Dm644 ${icons.advantagescope} $out/share/icons/hicolor/512x512/apps/wpilib-advantagescope.png
        runHook postInstall
      '';
      desktopItems = [ (desktopItem name "advantagescope" "wpilib-advantagescope") ];
      meta = meta name tool;
    };

  # Its Dart dconf reader stops at the "file-db:" lines of NixOS's own profile
  # (it only wants the title bar button theme from it).
  dconfProfile = pkgs.writeText "elastic-dconf-profile" "user-db:user\n";

  # Elastic's WPILib build: a Flutter app.
  elastic = name: tool:
    pkgs.stdenv.mkDerivation {
      pname = "elastic";
      inherit (tool) version;
      src = fetch name tool;
      nativeBuildInputs = with pkgs; [ unzip autoPatchelfHook makeWrapper copyDesktopItems ];
      buildInputs = with pkgs; [ stdenv.cc.cc.lib gtk3 glib pango cairo gdk-pixbuf harfbuzz atk libepoxy fontconfig libx11 libdrm libgbm ];
      # Only for running Dart code on a JVM, which Elastic doesn't.
      autoPatchelfIgnoreMissingDeps = [ "libjvm.so" ];
      runtimeDependencies = with pkgs; [ libGL ];
      sourceRoot = ".";
      installPhase = ''
        runHook preInstall
        mkdir -p $out/libexec
        cp -r . $out/libexec/elastic
        makeWrapper $out/libexec/elastic/elastic_dashboard $out/bin/elastic \
          --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [ pkgs.libGL ]} \
          --prefix XDG_DATA_DIRS : ${pkgs.gtk3}/share/gsettings-schemas/${pkgs.gtk3.name} \
          --prefix PATH : ${lib.makeBinPath [ pkgs.zenity pkgs.xdg-utils ]} \
          --set-default DCONF_PROFILE ${dconfProfile}
        install -Dm644 ${icons.elastic} $out/share/icons/hicolor/512x512/apps/wpilib-elastic.png
        runHook postInstall
      '';
      desktopItems = [ (desktopItem name "elastic" "wpilib-elastic") ];
      meta = meta name tool;
    };

  builders = { inherit native java advantagescope elastic; };

  tools = lib.mapAttrs' (name: tool:
    lib.nameValuePair (lib.toLower name) (builders.${tool.kind} name tool))
    spec.tools;
in
tools // {
  all = pkgs.buildEnv {
    name = "wpilib-${version}-tools";
    paths = lib.attrValues tools;
    pathsToLink = [ "/bin" "/share/applications" "/share/icons" ];
    passthru = {
      inherit tools;
      # As WPILib names them, for VS Code's Start Tool menu.
      names = lib.attrNames spec.tools;
    };
  };
}
