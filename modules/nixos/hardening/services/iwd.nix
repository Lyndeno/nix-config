# Draft for nixos/modules/services/networking/iwd.nix, layered on the project's
# own iwd.service (which already sets CapabilityBoundingSet, DevicePolicy=closed
# with /dev/rfkill, ProtectSystem=strict, StateDirectory). Runs as root and
# parses untrusted 802.11 and EAP frames from anything in radio range.
{commonHardening}: {
  config,
  lib,
  ...
}: let
  cfg = config.networking.wireless.iwd;
  # The built-in DHCP client needs inet and raw packet sockets, and iwd then
  # writes per-interface IPv6 sysctls (as it does when told to toggle IPv6).
  netconfig = cfg.settings.General.EnableNetworkConfiguration or false;
in {
  config = lib.mkIf cfg.enable {
    systemd.services.iwd.serviceConfig = lib.mapAttrs (_: lib.mkDefault) (commonHardening
      // {
        CapabilityBoundingSet = ["CAP_NET_ADMIN" "CAP_NET_RAW" "CAP_NET_BIND_SERVICE"];
        # /dev/rfkill; the project's unit allow-lists it via DeviceAllow.
        PrivateDevices = false;
        # nl80211 (netlink) and the kernel crypto API (AF_ALG). EAPoL rides
        # nl80211, so AF_PACKET is only for DHCP.
        RestrictAddressFamilies =
          ["AF_UNIX" "AF_NETLINK" "AF_ALG"]
          ++ lib.optionals netconfig ["AF_INET" "AF_INET6" "AF_PACKET"];
        ProtectKernelTunables = !(netconfig || cfg.settings ? Network.EnableIPv6);
        ProtectProc = "invisible";
        ProcSubset = "pid";
        # PrivateUsers stays off: it would make CAP_NET_ADMIN/CAP_NET_RAW
        # ineffective against the host's network namespace.
      });
  };
}
