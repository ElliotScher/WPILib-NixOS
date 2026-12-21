# What the app entries of WPILib's tools show: names, icons and descriptions, by tool.
# Shared by nix/tools.nix (each version's own entries) and nix/home-module.nix
# (one entry per tool, which asks for the version).
{ fetchurl }:
let
  # Pinned once; they don't change between releases.
  icon = name: hash: fetchurl { inherit name hash; url = "https://raw.githubusercontent.com/${iconPaths.${name}}"; };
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
    DriverStation = "Enable, drive and monitor the robot";
  };
in
{
  inherit icons wpilibIcon descriptions;
  # How an app entry names a tool, where its own name isn't a good one.
  displayName = name: { DriverStation = "FIRST Driver Station"; }.${name} or name;
  # An icon for any tool, by command: the Java tools have none of their own.
  iconFor = command: icons.${command} or wpilibIcon;
}
