{ config, lib, pkgs, ... }:
let
  cfg = config.programs.wpilib;
  inherit (import ./versions.nix { inherit lib; }) versions defaultToolsVersion;
  icons = {
    snowflake = ../icons/snowflake.svg;
    split = ../icons/split.svg;
    nixos-colors = ../icons/nixos-colors.svg;
    quadrants = ../icons/quadrants.svg;
  };

  # Every tool any version has, by command: { glass = "Glass"; ... }.
  toolNames = lib.foldl' (names: spec: names // lib.mapAttrs' (name: _: lib.nameValuePair (lib.toLower name) name) (spec.tools or { }))
    { } (lib.attrValues versions);
  toolMeta = pkgs.callPackage ./tool-meta.nix { };
  # One app entry per tool, which asks which version to start.
  toolEntries = lib.mapAttrs' (command: name: lib.nameValuePair "wpilib-${command}" {
    name = toolMeta.displayName name;
    genericName = toolMeta.descriptions.${name} or name;
    comment = "${toolMeta.descriptions.${name} or name}, from the WPILib version you pick";
    exec = "${lib.getExe cfg.package} tool ${command} --pick";
    icon = "${toolMeta.iconFor command}";
    categories = [ "Development" ];
    settings.StartupWMClass = command;
  }) toolNames;
in
{
  options.programs.wpilib = {
    enable = lib.mkEnableOption "the WPILib launcher (the `wpilib` command and app)";

    package = lib.mkOption {
      type = lib.types.package;
      default = import ./launcher.nix { inherit pkgs; inherit (cfg) searchRoot vscodeSettings; };
      defaultText = lib.literalMD "the launcher, with the options below";
      description = "The launcher to install.";
    };

    searchRoot = lib.mkOption {
      type = lib.types.str;
      default = config.home.homeDirectory;
      defaultText = lib.literalExpression "config.home.homeDirectory";
      example = "/home/me/robots";
      description = "Where the app looks for robot projects.";
    };

    vscodeSettings = lib.mkOption {
      type = (pkgs.formats.json { }).type;
      default = { };
      example = { "workbench.startupEditor" = "none"; };
      description = "VS Code settings for every WPILib version.";
    };

    icon = lib.mkOption {
      type = lib.types.either (lib.types.enum (lib.attrNames icons)) lib.types.path;
      default = "snowflake";
      description = "The app's icon: one of those in icons/, or a path to an image.";
    };

    toolEntries = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        An app entry per WPILib tool (Glass, SysId, AdvantageScope...), which asks
        which WPILib version's tool to start, newest first. A version's tool is
        downloaded the first time it's started, and kept for offline use.
      '';
    };

    tools = {
      # The launcher's versions always use their own tools; these are for
      # starting from the app menu or a terminal without it.
      enable = lib.mkEnableOption "one WPILib version's tools (Glass, SysId, AdvantageScope...) and their app entries";

      version = lib.mkOption {
        type = lib.types.enum (lib.attrNames versions);
        default = defaultToolsVersion;
        defaultText = lib.literalMD "the newest full release";
        example = "2027.1-1.0-beta";
        description = "The WPILib version whose tools to install.";
      };

      package = lib.mkOption {
        type = lib.types.package;
        default = (import ./tools.nix { inherit pkgs; inherit (cfg.tools) version; spec = versions.${cfg.tools.version}; }).all;
        defaultText = lib.literalMD "the tools of `programs.wpilib.tools.version`";
        description = "The tools to install.";
      };
    };
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.enable {
      home.packages = [ cfg.package ];

      xdg.desktopEntries = {
        wpilib = {
          name = "WPILib";
          genericName = "Robot Project Launcher";
          exec = lib.getExe cfg.package;
          icon = "${icons.${toString cfg.icon} or cfg.icon}";
          comment = cfg.package.meta.description;
          categories = [ "Development" "IDE" ];
          settings.StartupWMClass = "wpilib";
        };
      } // lib.optionalAttrs cfg.toolEntries toolEntries;
    })

    (lib.mkIf cfg.tools.enable {
      home.packages = [ cfg.tools.package ];
    })
  ];
}
