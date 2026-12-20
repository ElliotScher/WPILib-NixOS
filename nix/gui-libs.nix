# The OpenGL and X11 libraries WPILib's GLFW-based GUIs (the simulator GUI,
# Glass, SysId...) dlopen() at runtime rather than link to.
{ lib, buildEnv
, libglvnd, mesa, libx11, libxcb, libxcursor, libxext, libxi, libxinerama, libxrandr, libxrender, libxxf86vm
}:
buildEnv {
  name = "wpilib-gui-libs";
  paths = map lib.getLib [
    libglvnd mesa libx11 libxcb libxcursor libxext libxi libxinerama libxrandr libxrender libxxf86vm
  ];
  pathsToLink = [ "/lib" ];
}
