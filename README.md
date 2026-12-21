# WPILib-NixOS

Open, simulate, build and deploy any FRC robot project with any WPILib 2026 or
2027 version on NixOS, from one app or the `wpilib` command.

Unofficial: not affiliated with or endorsed by WPILib, *FIRST* or the NixOS
Foundation.

```
wpilib                                   # pick everything in a window
wpilib code ~/path/to/project            # VS Code, matching the project's version
wpilib sim --version 2027.1-1.0-beta     # project in the current directory
wpilib deploy . -- --dry-run             # extra Gradle arguments after --
wpilib shell                             # terminal with the right JDK and tools
wpilib tool glass                        # a tool, from the project's WPILib version
wpilib versions                          # or: wpilib tools, wpilib projects
```

The version picks the *tools*: the WPILib VS Code extension, the JDK, and the
apps that version's installer ships (see [Tools](#tools)). Project files
are never changed, and the code always builds against the GradleRIO version in
its `build.gradle`. Versions can run side by side, each with its own VS Code
data (sign-ins, history).

A version is downloaded the first time it's used and then kept, so it also works
offline at an event.

## Try it

```
nix run github:ElliotScher/WPILib-NixOS
```

Needs x86_64 NixOS with [nix-ld](https://github.com/nix-community/nix-ld)
(`programs.nix-ld.enable = true;`), which WPILib's prebuilt compilers can't start
without, and VS Code's `code` command for `wpilib code`.

## Install with home-manager

```nix
# flake.nix
inputs.wpilib-nixos = {
  url = "github:ElliotScher/WPILib-NixOS";
  inputs.nixpkgs.follows = "nixpkgs";
};

# home-manager configuration
imports = [ inputs.wpilib-nixos.homeModules.default ];
programs.wpilib = {
  enable = true;
  searchRoot = "/home/me/robots";   # where the app looks for projects
  icon = "nixos-colors";            # or "snowflake" (default), "split", "quadrants", a path
  vscodeSettings = { };             # for every version
};
```

The C/C++ extension is unfree, so your nixpkgs has to allow
`vscode-extension-ms-vscode-cpptools`.

## Tools

Every version comes with the tools its WPILib installer ships, at exactly the
versions that installer pins:

| | 2026 | 2027 |
|---|---|---|
| Glass, OutlineViewer, DataLogTool, SysId, wpical | ✓ | ✓ |
| roboRIO Team Number Setter, Shuffleboard, SmartDashboard, PathWeaver, RobotBuilder | ✓ | |
| AdvantageScope, Elastic (the releases the installer bundles) | ✓ | ✓ |
| FIRST Driver Station (see [below](#the-first-driver-station)) | | ✓ |

You can start them in four ways:

- **From the app menu.** With the home-manager module, every tool gets one app
  entry ("Glass", "SysId", "AdvantageScope"...). It asks which WPILib version to
  start, newest first (betas included). Only that version's tool is downloaded,
  the first time it's started, and it's kept for offline use after that.
  `programs.wpilib.toolEntries = false;` leaves the entries out.
- `wpilib tool NAME [PROJECT]`, or "Open a tool" in the app. Without
  `--version`, this uses the project's version, or the newest one outside a
  project; `--pick` asks, as the app entries do. `wpilib tools` lists a
  version's tools.
- By name (`glass`, `sysid`, `advantagescope`...) in `wpilib shell` and in VS
  Code's terminal. A version's environment includes all its tools, so they're
  downloaded along with it.
- VS Code's **WPILib: Start Tool**, in the 2026 and 2027 alpha extensions (the
  2027 beta extension no longer has it). The launcher links the tools into the
  folder that menu reads (`~/wpilib/<year>/tools`, or
  `~/.local/share/wpilib/<year>/tools` from 2027 alpha 8). If an official WPILib
  install already owns that folder, it's left alone, and the menu opens that
  install's tools. Versions from the same year share the folder, so the menu
  opens the tools of whichever of them was opened last.

### The FIRST Driver Station

From 2027 on, each version also has the FIRST Driver Station released with it
(`2027.1.0-beta` for `2027.1-1.0-beta`), from
[its own releases](https://github.com/wpilibsuite/FirstDriverStation-Public)
rather than the installer: `wpilib tool driverstation`, or the "FIRST Driver
Station" app entry. It differs from the other tools in three ways:

- **It's unfree.** Its license (in the package's `share/licenses`) lets you use
  it, but not pass it on. So it's only downloaded when you start it, not with
  the rest of its version, and it isn't in `wpilib shell` or VS Code's Start
  Tool (nor in `.all` of [On the system](#on-the-system): install
  `pkgs.wpilibTools."<version>".driverstation` for that). With home-manager or
  the overlay, your nixpkgs has to allow `first-driverstation`, as it does the
  C/C++ extension:

  ```nix
  nixpkgs.config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) [
    "vscode-extension-ms-vscode-cpptools" "first-driverstation"
  ];
  ```

- **It needs to read the keyboard and controllers**, which takes NixOS
  settings. Without them it quits with "No keyboard found":

  ```nix
  # NixOS configuration
  imports = [ inputs.wpilib-nixos.nixosModules.default ];
  programs.wpilib.driverStation = {
    enable = true;     # controllers (hidraw) for whoever is logged in
    users = [ "me" ];  # the input group, for /dev/input
  };
  ```

  The input group lets every program you run read every keyboard and mouse,
  which is what the Driver Station's own Linux instructions ask for too. Log
  out and back in afterwards.
- **It isn't a WPILib release**, so it may be newer than, or behave unlike, the
  tools of its version. Its settings and logs are in
  `~/.local/share/FIRSTDriverStation`.

### On the system

To have one version's tools installed like any other package instead, the
way [frc-nix](https://github.com/frc4451/frc-nix) does it, install them
system-wide. Your robot code still builds in the launcher's environments, which
keep their own tools.

```nix
programs.wpilib.tools = {
  enable = true;                    # works with or without programs.wpilib.enable
  version = "2027.1-1.0-beta";      # default: the newest full release
};
```

Without home-manager, add the overlay and use `pkgs.wpilibTools."<version>".all`,
or a single tool such as `pkgs.wpilibTools."2026.2.1".glass`, for example in
`environment.systemPackages`. The newest full release's tools can also be run
directly:

```
nix run github:ElliotScher/WPILib-NixOS#glass   # or sysid, advantagescope, shuffleboard...
nix build github:ElliotScher/WPILib-NixOS#tools-2027_1-1_0-beta
```

Each tool has an app entry named after its version, such as "Glass (WPILib
2026.2.1)", so different versions don't get mixed up.

## What it fixes, and where

Nothing is installed system-wide or in `~/.gradle`. Everything NixOS needs lives
in the environments the launcher starts:

- **Simulator GUI:** it looks for the OpenGL and X11 libraries only in the
  project's build directory, so a Gradle init script links them there.
- **JDKs:** Gradle doesn't look in the Nix store, so it's pointed at the
  environment's JDK.

Both are in a private Gradle home (`~/.local/share/wpilib-launcher/gradle`) that
shares its downloads with `~/.gradle`. To get the same fixes in another dev
shell:

```nix
pkgs.mkShell { shellHook = inputs.wpilib-nixos.lib.gradleHook pkgs; }
```

## Development

- `nix/versions.json`: the WPILib versions, and for each one its extension, JDK
  and tools, with hashes. It's generated from WPILib's installer releases: after
  a release, run `scripts/update-versions.sh` (needs a logged-in `gh`) and commit
  the result. Versions are named as WPILib and GradleRIO name them; from 2027 on
  that's `2027.1-1.0-beta`, even where the VS Code extension says
  `2027.1.1-beta-1`.
- `nix/environments.nix`: one environment per version.
- `nix/tools.nix`: a version's tools, from WPILib's Maven and the AdvantageScope,
  Elastic and FIRST Driver Station releases.
- `nix/nixos-module.nix`: the Driver Station's controller access.
- `nix/gradle-home.nix`: the Gradle fixes.
- `scripts/`: the launcher and its tests.
- `nix run . -- ARGS` runs the checkout; `nix flake check` tests everything.

## License

MIT. The icons are derived from the [WPILib logo](https://github.com/wpilibsuite/vscode-wpilib)
(BSD 3-Clause) and the [NixOS logo](https://github.com/NixOS/nixos-artwork)
(CC BY 4.0).
