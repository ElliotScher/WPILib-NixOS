# What the FIRST Driver Station (2027 on) needs from the system, which a
# home-manager module can't do: reading the keyboard and controllers.
{ config, lib, pkgs, ... }:
let
  cfg = config.programs.wpilib.driverStation;
in
{
  options.programs.wpilib.driverStation = {
    enable = lib.mkEnableOption ''
      controller access for the FIRST Driver Station: hidraw devices for the
      logged-in user, and /dev/input for `users`
    '';

    users = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "me" ];
      description = ''
        Users to add to the input group. The Driver Station won't start without
        reading the keyboard, through /dev/input; that group lets every program
        of these users read every keyboard and mouse.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # As the Driver Station's README asks: hidraw for whoever is logged in. Not
    # extraRules: those come after 73-seat-late.rules, too late for uaccess.
    services.udev.packages = [
      (pkgs.writeTextDir "lib/udev/rules.d/72-first-driverstation-hidraw.rules" ''
        KERNEL=="hidraw*", SUBSYSTEM=="hidraw", MODE="0660", TAG+="uaccess"
      '')
    ];
    users.users = lib.genAttrs cfg.users (_: { extraGroups = [ "input" ]; });
  };
}
