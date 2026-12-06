# Draft for nixos/modules/services/search/tika.nix. Unauthenticated parser for
# untrusted documents behind paperless; needs only TCP and its own state dir.
{commonHardening}: {
  config,
  lib,
  ...
}: {
  config = lib.mkIf config.services.tika.enable {
    systemd.services.tika.serviceConfig = lib.mapAttrs (_: lib.mkDefault) (commonHardening
      // {
        # The JVM's JIT needs writable+executable memory.
        MemoryDenyWriteExecute = false;
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
        # Hide other users' processes.
        ProtectProc = "invisible";
        ProcSubset = "pid";
      });
  };
}
