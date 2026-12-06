# Parses printer announcements from the LAN (DNS-SD via avahi, optionally CUPS
# browse packets) as root and creates queues through cupsd's socket. It never
# needs privileges beyond its own cache directory, so it keeps none.
{commonHardening}: {
  config,
  lib,
  ...
}: {
  config = lib.mkIf (config.services.printing.enable && config.services.printing.browsed.enable) {
    systemd.services.cups-browsed.serviceConfig = lib.mapAttrs (_: lib.mkDefault) (commonHardening
      // {
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6" "AF_NETLINK"];
        PrivateUsers = true;
        ProtectProc = "invisible";
        ProcSubset = "pid";
        SystemCallFilter = commonHardening.SystemCallFilter ++ ["~@privileged"];
        # cupsd's preStart creates it 0700; keep that mode.
        CacheDirectory = "cups";
        CacheDirectoryMode = "0700";
      });
  };
}
