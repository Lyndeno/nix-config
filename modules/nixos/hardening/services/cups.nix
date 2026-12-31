# cupsd runs as root and parses jobs from the network (IPP) and local users,
# then forks filters and backends, dropping to the lp user for most of them.
# It keeps the capabilities it needs for that. USB printers need /dev/bus/usb,
# so PrivateDevices stays off. MemoryDenyWriteExecute is left off because
# filters are third-party driver code (e.g. hplip's Python) that may map
# executable memory.
{commonHardening}: {
  config,
  lib,
  ...
}: {
  config = lib.mkIf config.services.printing.enable {
    # cupsd regenerates /etc/printcap in place; ProtectSystem can only open up a path that exists.
    systemd.tmpfiles.rules = ["f /etc/printcap 0644 root root -"];
    systemd.services.cups.serviceConfig = lib.mapAttrs (_: lib.mkDefault) (removeAttrs commonHardening ["MemoryDenyWriteExecute"]
      // {
        # Spool, state, cache and log directories are all under /var, created by preStart.
        ProtectSystem = "full";
        ReadWritePaths = ["-/etc/printcap"];
        PrivateDevices = false;
        # Filters and backends run as other uids (lp), so the root uid must map.
        PrivateUsers = false;
        # Switch to lp, chown the spool, signal filters, read root-owned printer config and bind port 631.
        CapabilityBoundingSet = ["CAP_SETUID" "CAP_SETGID" "CAP_CHOWN" "CAP_FOWNER" "CAP_DAC_OVERRIDE" "CAP_KILL" "CAP_NET_BIND_SERVICE"];
        # netlink is libusb's hotplug socket for the usb backend.
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6" "AF_NETLINK"];
        SystemCallFilter = commonHardening.SystemCallFilter ++ ["@privileged" "@resources"];
        # cupsd sets file and socket modes itself and the world-accessible socket must stay so.
        UMask = "0022";
      });
  };
}
