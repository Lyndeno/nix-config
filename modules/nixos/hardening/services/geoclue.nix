# Runs as the geoclue user with network access; untrusted input is beacondb
# JSON and NMEA from LAN hosts. ProtectProc stays off: geoclue reads callers'
# /proc/<pid>/cgroup to identify flatpak apps, and hiding it would treat them
# as system apps that skip the agent prompt.
{
  config,
  lib,
  ...
}: {
  config = lib.mkIf config.services.geoclue2.enable {
    systemd.services.geoclue.serviceConfig = lib.mapAttrs (_: lib.mkDefault) {
      CapabilityBoundingSet = "";
      RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6" "AF_NETLINK"];
      RestrictNamespaces = true;
      RestrictSUIDSGID = true;
      LockPersonality = true;
      PrivateDevices = true;
      PrivateUsers = true;
      ProtectClock = true;
      ProtectHostname = true;
      ProtectKernelLogs = true;
      RemoveIPC = true;
      UMask = "0077";
      SystemCallArchitectures = "native";
      SystemCallFilter = ["@system-service" "~@privileged"];
      SystemCallErrorNumber = "EPERM";
    };
  };
}
