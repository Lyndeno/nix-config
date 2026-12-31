# meta.description = "Niri compositor user config (keybinds, layout)"
{
  flake,
  inputs,
  ...
}: {
  config,
  pkgs,
  lib,
  osConfig,
  ...
}: {
  imports = [
    flake.homeModules.wlroots
    inputs.nfsm-flake.homeModules.default
    ./includes/base.nix
    ./includes/input.nix
    ./includes/layout.nix
    ./includes/window-rules.nix
    ./includes/keybinds.nix
  ];

  wayland.windowManager.niri = {
    enable = true;
    inherit (osConfig.programs.niri) package;
    # The NixOS module already provides these.
    systemd.enable = false;
    portalPackage = null;
    xwaylandSatellitePackage = null;
  };

  services = {
    hyprpaper.enable = true;
    nfsm.enable = true;
  };

  # Blurred wallpaper behind niri's overview; hyprpaper draws the normal one.
  systemd.user.services.swaybg = {
    Install.WantedBy = [config.wayland.systemd.target];

    Unit = {
      ConditionEnvironment = "WAYLAND_DISPLAY";
      Description = "swaybg";
      After = [config.wayland.systemd.target];
      PartOf = [config.wayland.systemd.target];
    };

    Service = {
      ExecStart = lib.escapeShellArgs [
        (lib.getExe pkgs.swaybg)
        "--mode"
        "fill"
        "--image"
        pkgs.wallpaper.blurred.darken
      ];
      Restart = "on-failure";
      RestartSec = 10;
    };
  };
}
