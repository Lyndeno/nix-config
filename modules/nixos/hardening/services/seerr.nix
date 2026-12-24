# Draft for nixos/modules/services/misc/seerr.nix, which already sets the
# Protect*/Private* basics; this adds the missing capability, address-family,
# namespace, syscall and /proc restrictions. Also applies to nixarr's own seerr
# unit, which morpheus uses instead of services.seerr.
{commonHardening}: {
  config,
  lib,
  ...
}: {
  config = lib.mkIf (config.services.seerr.enable || lib.attrByPath ["nixarr" "seerr" "enable"] false config) {
    systemd.services.seerr.serviceConfig = lib.mapAttrs (_: lib.mkDefault) (commonHardening
      // {
        # V8's JIT needs writable+executable memory.
        MemoryDenyWriteExecute = false;
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
        ProtectProc = "invisible";
        ProcSubset = "pid";
      });
  };
}
