# Root, network-facing (WireGuard and the tailnet). Needs real networking, the
# TUN device and a few capabilities, so the baseline is loosened rather than
# sandboxed further. Ported from ls/hardening.
{commonHardening}: {
  config,
  lib,
  ...
}: {
  config = lib.mkIf config.services.tailscale.enable {
    # tailscaled sets this itself at startup, which ProtectKernelTunables blocks.
    boot.kernel.sysctl."net.ipv4.conf.all.src_valid_mark" = lib.mkDefault 1;

    systemd.services.tailscaled.serviceConfig = lib.mapAttrs (_: lib.mkDefault) (commonHardening
      // {
        # TUN device, routes, netfilter rules, and MagicDNS on :53.
        CapabilityBoundingSet = ["CAP_NET_ADMIN" "CAP_NET_RAW" "CAP_NET_BIND_SERVICE"];
        AmbientCapabilities = ["CAP_NET_ADMIN" "CAP_NET_RAW" "CAP_NET_BIND_SERVICE"];
        PrivateDevices = false;
        # TPM for Tailscale's optional state sealing and attestation keys.
        DeviceAllow = ["/dev/net/tun rw" "/dev/tpmrm0 rw"];
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6" "AF_NETLINK"];
        # tailscaled shells out to modprobe for its v6nat check.
        ProtectKernelModules = false;
        PrivateMounts = true;
        # openresolv, when it is the resolver, rewrites /etc/resolv.conf from its state.
        ReadWritePaths = lib.optionals config.networking.resolvconf.enable ["/etc/resolv.conf" "/run/resolvconf"];
        # PrivateUsers stays off: it would make CAP_NET_ADMIN/CAP_NET_RAW
        # ineffective against the host netns.
      });
  };
}
