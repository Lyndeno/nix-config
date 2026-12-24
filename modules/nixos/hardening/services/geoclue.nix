# Runs as the geoclue user with network access; untrusted input is beacondb
# JSON and NMEA from LAN hosts. ProtectProc stays off: geoclue reads callers'
# /proc/<pid>/cgroup to identify flatpak apps, and hiding it would treat them
# as system apps that skip the agent prompt.
{commonHardening}: {
  config,
  lib,
  ...
}: {
  config = lib.mkIf config.services.geoclue2.enable {
    systemd.services.geoclue.serviceConfig = lib.mapAttrs (_: lib.mkDefault) (commonHardening
      // {
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6" "AF_NETLINK"];
        PrivateUsers = true;
        SystemCallFilter = commonHardening.SystemCallFilter ++ ["~@privileged"];
      });
  };
}
