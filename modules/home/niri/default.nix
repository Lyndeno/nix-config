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

  config = {
    wayland.windowManager.niri = {
      enable = true;
      inherit (osConfig.programs.niri) package;
      # The NixOS module already provides these.
      systemd.enable = false;
      portalPackage = null;
      xwaylandSatellitePackage = null;
    };

    services.hyprpaper.enable = true;

    services = {
      awww = {
        enable = true;
      };
      nfsm = {
        enable = true;
      };
    };

    systemd.user.services.awww-client = let
      awwwCfg = config.services.awww;
    in {
      Install = {
        WantedBy = [config.wayland.systemd.target];
      };

      Unit = {
        ConditionEnvironment = "WAYLAND_DISPLAY";
        Description = "awww-client";
        After = [config.wayland.systemd.target "awww.service"];
        PartOf = [config.wayland.systemd.target];
      };

      Service = {
        ExecStart = lib.escapeShellArgs (
          [
            (lib.getExe' awwwCfg.package "${awwwCfg.package.meta.mainProgram}")
          ]
          ++ [
            "img"
            pkgs.wallpaper.blurred.darken
          ]
        );
        Environment = [
          "PATH=$PATH:${lib.makeBinPath [awwwCfg.package]}"
        ];
        Restart = "on-failure";
        RestartSec = 10;
      };
    };
  };
}
