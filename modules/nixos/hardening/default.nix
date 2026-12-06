# meta.description = "systemd sandboxing for individual services, one file per unit"
#
# Each file in ./services hardens one unit, only when its service is enabled,
# and only adds settings nixpkgs leaves unset. Values are mkDefault so a host
# can relax one with a plain definition.
{
  imports = [
    ./services/automatic-timezoned.nix
    ./services/geoclue.nix
  ];
}
