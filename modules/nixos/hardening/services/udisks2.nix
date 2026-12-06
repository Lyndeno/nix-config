# udisksd mounts filesystems from removable media, whose contents are
# untrusted. It cannot use a mount namespace (ProtectSystem, PrivateTmp,
# PrivateDevices, ProtectKernel*, ...): mounts made inside one would not show
# up for the user, and it must see every block device. So it keeps to the
# filters that need no namespace. No network: it only listens for kernel
# uevents (AF_NETLINK) and talks to D-Bus (AF_UNIX).
{commonHardening}: {
  config,
  lib,
  ...
}: {
  config = lib.mkIf config.services.udisks2.enable {
    systemd.services.udisks2.serviceConfig = lib.mapAttrs (_: lib.mkDefault) {
      inherit
        (commonHardening)
        LockPersonality
        NoNewPrivileges
        ProtectClock
        ProtectHostname
        RemoveIPC
        RestrictNamespaces
        RestrictRealtime
        RestrictSUIDSGID
        SystemCallArchitectures
        SystemCallErrorNumber
        ;
      MemoryDenyWriteExecute = true;
      RestrictAddressFamilies = ["AF_UNIX" "AF_NETLINK"];
      IPAddressDeny = "any";
      # Mounting, chown'ing and opening raw devices for the mounted user.
      CapabilityBoundingSet = ["CAP_SYS_ADMIN" "CAP_CHOWN" "CAP_FOWNER" "CAP_DAC_OVERRIDE" "CAP_SYS_RAWIO" "CAP_MKNOD" "CAP_SETUID" "CAP_SETGID"];
      SystemCallFilter = ["@system-service" "@mount"];
    };
  };
}
