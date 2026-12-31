# nsncd answers name-service queries from every local process and loads NSS
# modules (DNS, mDNS, systemd-resolved, ...) in-process, so a bug in a module
# or a crafted DNS/mDNS reply lands in a long-lived daemon. nixpkgs already
# runs it as an unprivileged user with ProtectSystem=strict and PrivateTmp,
# at normal priority. Only nsncd is covered: glibc's nscd forks and keeps
# shared-memory caches.
{commonHardening}: {
  config,
  lib,
  ...
}: {
  config = lib.mkIf (config.services.nscd.enable && config.services.nscd.enableNsncd) {
    systemd.services.nscd.serviceConfig = lib.mapAttrs (_: lib.mkDefault) (commonHardening
      // {
        # nss_dns and nss_mdns resolve over the network; netlink is getifaddrs.
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6" "AF_NETLINK"];
        # A lookup never needs to change identity.
        SystemCallFilter = commonHardening.SystemCallFilter ++ ["~@privileged"];
      });
  };
}
