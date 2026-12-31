# Draft for nixos/modules/services/web-apps/lubelogger.nix, which already sets
# capabilities, devices, /tmp, home, address families and namespaces (these
# win over the mkDefaults here); this adds the rest of the baseline.
{commonHardening}: {
  config,
  lib,
  ...
}: {
  config = lib.mkIf config.services.lubelogger.enable {
    systemd.services.lubelogger.serviceConfig = lib.mapAttrs (_: lib.mkDefault) (commonHardening
      // {
        # .NET's JIT needs writable+executable memory.
        MemoryDenyWriteExecute = false;
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
        ProtectProc = "invisible";
        ProcSubset = "pid";
      });
  };
}
