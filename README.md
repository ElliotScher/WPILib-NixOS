# WPILib-NixOS

Open, simulate, build and deploy any FRC robot project with any WPILib 2026 or
2027 version on NixOS, from one app or the `wpilib` command.

Unofficial: not affiliated with or endorsed by WPILib, *FIRST* or the NixOS
Foundation.

```
wpilib                                   # pick everything in a window
wpilib code ~/path/to/project            # VS Code, matching the project's version
wpilib sim --version 2027.0.0-alpha-7    # project in the current directory
wpilib deploy . -- --dry-run             # extra Gradle arguments after --
wpilib shell                             # terminal with the right JDK
wpilib versions                          # or: wpilib projects
```

The version picks the *tools* (WPILib VS Code extension and JDK). Project files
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

- `nix/versions.json`: the WPILib versions. After a release, run
  `scripts/update-versions.sh` (needs a logged-in `gh`) and commit the result.
- `nix/environments.nix`: one environment per version.
- `nix/gradle-home.nix`: the Gradle fixes.
- `scripts/`: the launcher and its tests.
- `nix run . -- ARGS` runs the checkout; `nix flake check` tests everything.

## License

MIT. The icons are derived from the [WPILib logo](https://github.com/wpilibsuite/vscode-wpilib)
(BSD 3-Clause) and the [NixOS logo](https://github.com/NixOS/nixos-artwork)
(CC BY 4.0).
