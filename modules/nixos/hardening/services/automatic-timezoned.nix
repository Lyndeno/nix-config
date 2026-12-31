# Upstream candidates on top of nixpkgs' commonHardening for the daemon. It only
# reads /proc/self, so the process-tree and /proc subset restrictions are safe.
_: {
  config,
  lib,
  ...
}: {
  config = lib.mkIf config.services.automatic-timezoned.enable {
    systemd.services.automatic-timezoned.serviceConfig = {
      ProtectProc = lib.mkDefault "invisible";
      ProcSubset = lib.mkDefault "pid";
      # Appended after nixpkgs' "@system-service" allow list; order matters.
      SystemCallFilter = lib.mkAfter ["~@privileged"];
    };
  };
}
