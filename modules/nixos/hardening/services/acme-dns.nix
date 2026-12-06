# Root-less DNS server and HTTP API exposed to the internet. nixpkgs only sets
# DynamicUser and the package's unit grants CAP_NET_BIND_SERVICE for :53, so the
# rest of the baseline applies. PrivateUsers stays off: a user namespace does
# not own the host netns, so the ambient capability would not let it bind :53.
{commonHardening}: {
  config,
  lib,
  ...
}: {
  config = lib.mkIf config.services.acme-dns.enable {
    systemd.services.acme-dns.serviceConfig = lib.mapAttrs (_: lib.mkDefault) (commonHardening
      // {
        CapabilityBoundingSet = ["CAP_NET_BIND_SERVICE"];
        AmbientCapabilities = ["CAP_NET_BIND_SERVICE"];
        # DNS and HTTP listeners, plus postgres if configured.
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
        # The daemon has no business with privileged or exec-style syscalls.
        SystemCallFilter = commonHardening.SystemCallFilter ++ ["~@privileged"];
        ProtectProc = "invisible";
        ProcSubset = "pid";
      });
  };
}
