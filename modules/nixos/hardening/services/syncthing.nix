# nixpkgs already sandboxes syncthing heavily; this fills the gaps. Synced
# folders and dataDir live in a user's home, so the baseline's home and
# read-only filesystem protections are relaxed. Ported from ls/hardening.
{commonHardening}: {
  config,
  lib,
  ...
}: {
  config = lib.mkIf config.services.syncthing.enable {
    systemd.services.syncthing.serviceConfig = lib.mapAttrs (_: lib.mkDefault) (commonHardening
      // {
        ProtectHome = false;
        # strict would also make /home read-only; folders can be anywhere.
        ProtectSystem = "full";
        # It runs as the desktop user; stopping it would wipe that user's IPC objects.
        RemoveIPC = false;
        # netlink lists interfaces for local discovery.
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6" "AF_NETLINK"];
      });
  };
}
