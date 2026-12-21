# The tools of one WPILib release, as its installer ships them: WPILib's own
# (Glass, SysId, ... and for 2026 also Shuffleboard and the other Java tools)
# at the release's version, and the AdvantageScope and Elastic it bundles.
# From 2027 on, also the FIRST Driver Station released with it.
#
# Returns one package per tool, named by its command (`glass`, `sysid`, ...),
# and `all`: every one of them but the Driver Station, with their desktop
# entries.
#
# Like frc-nix's packages, but made from the exact artifacts named in
# nix/versions.json for this version, rather than for one version only.
{ pkgs, version, spec }:
let
  inherit (pkgs) lib;
  guiLibs = pkgs.callPackage ./gui-libs.nix { };
  jdk = pkgs."jdk${toString spec.jdk}";

  inherit (pkgs.callPackage ./tool-meta.nix { }) icons wpilibIcon descriptions displayName;

  # A desktop entry per tool; the version is in the name, as several
  # versions' tools can be installed at once. It starts its own version's
  # binary by path, not whichever `glass` comes first on PATH.
  desktopItem = name: command: iconFile: pkgs.makeDesktopItem {
    name = "wpilib-${version}-${command}";
    desktopName = "${displayName name} (WPILib ${version})";
    genericName = descriptions.${name} or name;
    comment = "${descriptions.${name} or name}, from WPILib ${version}";
    exec = "@out@/bin/${command} %F";
    icon = iconFile;
    categories = [ "Development" ];
    startupWMClass = command;
  };

  installDesktopItem = item: ''
    install -Dm644 -t $out/share/applications ${item}/share/applications/*.desktop
    substituteInPlace $out/share/applications/*.desktop --replace-fail @out@ $out
  '';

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
      nativeBuildInputs = with pkgs; [ unzip autoPatchelfHook makeWrapper ];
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
      postInstall = installDesktopItem (desktopItem name command "wpilib-${command}");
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
      nativeBuildInputs = with pkgs; [ makeWrapper ];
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
      postInstall = installDesktopItem (desktopItem name command "wpilib-${command}");
      meta = meta name tool // { sourceProvenance = [ lib.sourceTypes.binaryBytecode ]; };
    };

  # AdvantageScope's WPILib build: an Electron app.
  advantagescope = name: tool:
    pkgs.stdenv.mkDerivation {
      pname = "advantagescope";
      inherit (tool) version;
      src = fetch name tool;
      nativeBuildInputs = with pkgs; [ unzip autoPatchelfHook makeWrapper ];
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
      postInstall = installDesktopItem (desktopItem name "advantagescope" "wpilib-advantagescope");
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
      nativeBuildInputs = with pkgs; [ unzip autoPatchelfHook makeWrapper ];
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
      postInstall = installDesktopItem (desktopItem name "elastic" "wpilib-elastic");
      meta = meta name tool;
    };

  # The FIRST Driver Station (2027 on): a self-contained .NET (Avalonia) app.
  # Its license lets you use it, not pass it on, so it's unfree, and it's left
  # out of `all` (and so of the environments): it's only downloaded when it's
  # started. It reads the keyboard and controllers through /dev/input and
  # hidraw, which nixosModules.default gives access to. All it loads is in its
  # RUNPATH, so it also works setgid, where the loader ignores LD_LIBRARY_PATH.
  driverstation = name: tool:
    pkgs.stdenv.mkDerivation {
      pname = "first-driverstation";
      inherit (tool) version;
      src = fetch name tool;
      nativeBuildInputs = with pkgs; [ autoPatchelfHook ];
      # Linked, and what its SDL may dlopen() (from its ELF dlopen notes).
      buildInputs = with pkgs; [ stdenv.cc.cc.lib libinput libusb1 avahi fontconfig ] ++ sdlLibs;
      autoPatchelfIgnoreMissingDeps = sdlIgnored;
      # What .NET and Avalonia dlopen() without saying so.
      runtimeDependencies = with pkgs; [
        libGL libglvnd libgbm libdrm wayland libxkbcommon libx11 libice libsm libxcursor libxext
        libxfixes libxi libxrandr dbus gtk3
      ] ++ map lib.getLib [ icu openssl krb5 systemd ];
      sourceRoot = ".";
      dontStrip = true; # .NET's single-file bundle sits after the ELF
      installPhase = ''
        runHook preInstall
        mkdir -p $out/libexec/driverstation $out/bin $out/share/licenses/first-driverstation
        install -m755 FirstDriverStation $out/libexec/driverstation/
        install -m644 *.so $out/libexec/driverstation/
        install -m644 License.txt $out/share/licenses/first-driverstation/
        ln -s $out/libexec/driverstation/FirstDriverStation $out/bin/driverstation
        install -Dm644 ${wpilibIcon} $out/share/icons/hicolor/scalable/apps/wpilib-driverstation.svg
        runHook postInstall
      '';
      postInstall = installDesktopItem (desktopItem name "driverstation" "wpilib-driverstation");
      meta = meta name tool // {
        description = "FIRST Driver Station ${tool.version}, for WPILib ${version}";
        homepage = "https://github.com/wpilibsuite/FirstDriverStation-Public";
        license = lib.licenses.unfree;
        mainProgram = "driverstation";
      };
    };

  builders = { inherit native java advantagescope elastic driverstation; };

  build = specs: lib.mapAttrs' (name: tool:
    lib.nameValuePair (lib.toLower name) (builders.${tool.kind} name tool))
    specs;
  # Those that come with the version's environment: all but the Driver Station.
  bundled = lib.filterAttrs (_: tool: tool.kind != "driverstation") spec.tools;
in
build spec.tools // {
  all = pkgs.buildEnv {
    name = "wpilib-${version}-tools";
    paths = lib.attrValues (build bundled);
    pathsToLink = [ "/bin" "/share/applications" "/share/icons" ];
    passthru = {
      tools = build bundled;
      # As WPILib names them, for VS Code's Start Tool menu.
      names = lib.attrNames bundled;
    };
  };
}
