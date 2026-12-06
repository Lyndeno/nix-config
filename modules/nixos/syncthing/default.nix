# meta.description = "Syncthing file synchronisation"
{config, ...}: let
  cfg = config.services.syncthing;
in {
  services.syncthing = {
    enable = true;
    user = "lsanche";
    dataDir = "/home/lsanche";
    configDir = "/home/lsanche/.config/syncthing";
    openDefaultPorts = true;
  };

  # Folders are added in the web GUI, so the AppArmor profile cannot see them.
  security.apparmor.includes."local/syncthing" = ''
    ${cfg.dataDir}/Documents/{,**} rwkl,
  '';
}
