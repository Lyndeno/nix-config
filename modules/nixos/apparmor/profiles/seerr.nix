# Draft for nixos/modules/services/misc/seerr.nix. The profile has no attachment
# path and is applied with the unit's AppArmorProfile=, so it covers nixarr's
# own seerr unit too (which runs the same binary as another user with another
# state directory). The state directory is read from the unit's environment.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.seerr;
  nixarr = lib.attrByPath ["nixarr" "seerr"] {enable = false;} config;
  enable = cfg.enable || nixarr.enable;
  package =
    if cfg.enable
    then cfg.package
    else nixarr.package;
  configDir = lib.removeSuffix "/" config.systemd.services.seerr.environment.CONFIG_DIRECTORY;
in {
  config = lib.mkIf (enable && config.security.apparmor.enable) {
    security.apparmor.policies.seerr = {
      state = lib.mkDefault config.security.apparmorProfiles.defaultState;
      profile = ''
        abi <abi/4.0>,
        include <tunables/global>

        profile seerr flags=(attach_disconnected) {
          include <abstractions/base>
          include <abstractions/nameservice>
          include <abstractions/ssl_certs>
          include "${pkgs.apparmorRulesFromClosure {
          name = "seerr";
          # Default rules minus libexec ix: executables are listed by hand below.
          baseRules = [
            "$path r"
            "$path/etc/** r"
            "$path/share/** mr"
            "$path/lib/**.so* mr"
            "$path/lib64/**.so* mr"
            "$path/lib/** r"
            "$path/lib64/** r"
          ];
        } [package]}"

          # makeWrapper-style script -> node
          ${lib.getExe package} r,
          ${pkgs.bash}/bin/bash ix,
          ${lib.getExe pkgs.nodejs-slim_22} ix,

          # State: sqlite database, settings.json, logs, image cache (DynamicUser
          # keeps the real StateDirectory under private/)
          owner ${configDir}/{,**} rwk,
          owner /var/lib/private/seerr/{,**} rwk,

          network inet stream,
          network inet6 stream,
          network inet dgram,
          network inet6 dgram,
          @{PROC}/@{pid}/cgroup r,
          /sys/fs/cgroup/**/memory.{max,high} r,
          # node probes for a controlling terminal
          deny /dev/tty rw,

          include if exists <local/seerr>
        }
      '';
    };

    systemd.services.seerr.serviceConfig.AppArmorProfile = lib.mkIf (config.security.apparmor.policies.seerr.state != "disable") (lib.mkDefault "seerr");
  };
}
