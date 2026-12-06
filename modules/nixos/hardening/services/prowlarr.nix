# Draft for nixos/modules/services/misc/servarr/prowlarr.nix, which sets no
# sandboxing (sonarr and radarr already set most of this). Indexer proxy that
# fetches from arbitrary remote sites, so it only needs TCP/UDP sockets.
{commonHardening}: {
  config,
  lib,
  ...
}: {
  config = lib.mkIf config.services.prowlarr.enable {
    systemd.services.prowlarr.serviceConfig = lib.mapAttrs (_: lib.mkDefault) (commonHardening
      // {
        # .NET's JIT needs writable+executable memory.
        MemoryDenyWriteExecute = false;
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
        ProtectProc = "invisible";
        ProcSubset = "pid";
      });
  };
}
