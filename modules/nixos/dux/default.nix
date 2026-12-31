# meta.description = "Dux Modular Shell on top of niri, replacing the wlroots bar and daemons"
{flake, ...}: {
  config,
  lib,
  ...
}: {
  # The shell is its own polkit agent.
  security.soteria.enable = lib.mkForce false;

  # Indexed file search for the launcher.
  programs.dux-search.enable = true;

  # KDE Connect, reachable over Tailscale only.
  networking.firewall.interfaces."${config.services.tailscale.interfaceName}" = let
    kdeconnect = [
      {
        from = 1714;
        to = 1764;
      }
    ];
  in {
    allowedTCPPortRanges = kdeconnect;
    allowedUDPPortRanges = kdeconnect;
  };

  home-manager.users.lsanche.imports = [flake.homeModules.dux];
}
