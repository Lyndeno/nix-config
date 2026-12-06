# Draft for nixos/modules/services/web-apps/vikunja.nix. A Go web app that talks
# to the network (HTTP, SMTP, webhooks) and its database, in sqlite or over
# TCP/unix sockets; nothing in the baseline needs loosening beyond sockets.
{commonHardening}: {
  config,
  lib,
  ...
}: {
  config = lib.mkIf config.services.vikunja.enable {
    systemd.services.vikunja.serviceConfig = lib.mapAttrs (_: lib.mkDefault) (commonHardening
      // {
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
        ProtectProc = "invisible";
        ProcSubset = "pid";
      });
  };
}
