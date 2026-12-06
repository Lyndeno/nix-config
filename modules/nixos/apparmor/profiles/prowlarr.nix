# Draft for nixos/modules/services/misc/servarr/prowlarr.nix. The profile has no
# attachment path and is applied with the unit's AppArmorProfile=, so it also
# covers nixarr's own prowlarr unit (a different user and data directory). The
# data directory is taken from the unit's -data= argument. With a custom
# services.prowlarr.dataDir it is a bind mount over /var/lib/private/prowlarr,
# and the kernel checks the path as seen inside the unit's mount namespace.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.prowlarr;
  dataDir = lib.removeSuffix "/" (builtins.head (builtins.match ".* -data=([^ ]+).*" (lib.last (lib.toList config.systemd.services.prowlarr.serviceConfig.ExecStart))));
in {
  config = lib.mkIf (cfg.enable && config.security.apparmor.enable) {
    security.apparmor.policies.prowlarr = {
      state = lib.mkDefault config.security.apparmorProfiles.defaultState;
      profile = ''
        abi <abi/4.0>,
        include <tunables/global>

        profile prowlarr flags=(attach_disconnected) {
          include <abstractions/base>
          include <abstractions/nameservice>
          include <abstractions/ssl_certs>
          include "${pkgs.apparmorRulesFromClosure {
          name = "prowlarr";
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
        } [cfg.package]}"

          # makeWrapper-style script -> .NET apphost
          ${lib.getExe cfg.package} r,
          ${pkgs.bash}/bin/bash ix,
          ${cfg.package}/lib/prowlarr/Prowlarr mrix,
          ${cfg.package}/lib/prowlarr/** mrk,

          # State: sqlite database, config.xml, logs, backups (DynamicUser keeps
          # the real StateDirectory under private/)
          owner ${dataDir}/{,**} rwk,
          owner /var/lib/private/prowlarr/{,**} rwk,

          # ASP.NET data protection writes its key ring through a temp file
          owner /tmp/{,**} rwk,

          # .NET runtime: process and NUMA discovery, thread names
          @{PROC}/@{pid}/mountinfo r,
          @{PROC}/@{pid}/task/ r,
          /sys/devices/system/cpu/cpu*/cache/index*/{level,size} r,
          /etc/ r,
          @{PROC}/@{pid}/{stat,status,cmdline} rk,
          @{PROC}/@{pid}/cgroup r,
          @{PROC}/@{pid}/maps rk,
          @{PROC}/@{pid}/task/*/stat rk,
          @{PROC}/@{pid}/task/*/comm w,
          @{PROC}/ r,
          # Distro detection
          ${config.environment.etc."os-release".source} rk,
          ${config.environment.etc."lsb-release".source} rk,
          ${config.environment.etc.issue.source} rk,
          /sys/devices/system/node/ r,
          # The runtime probes for a controlling terminal and its LTTng tracing provider
          deny /dev/tty rw,
          deny /dev/shm/lttng-ust-** rwk,

          network inet stream,
          network inet6 stream,
          network inet dgram,
          network inet6 dgram,
          include if exists <local/prowlarr>
        }
      '';
    };

    systemd.services.prowlarr.serviceConfig.AppArmorProfile = lib.mkIf (config.security.apparmor.policies.prowlarr.state != "disable") (lib.mkDefault "prowlarr");
  };
}
