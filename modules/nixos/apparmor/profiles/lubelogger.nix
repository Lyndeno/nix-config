# Draft for nixos/modules/services/web-apps/lubelogger.nix. The profile has no
# attachment path and is applied with the unit's AppArmorProfile=.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.lubelogger;
  dataDir = "/var/lib/${cfg.dataDir}";
in {
  config = lib.mkIf (cfg.enable && config.security.apparmor.enable) {
    security.apparmor.policies.lubelogger = {
      state = lib.mkDefault config.security.apparmorProfiles.defaultState;
      profile = ''
        abi <abi/4.0>,
        include <tunables/global>

        profile lubelogger flags=(attach_disconnected) {
          include <abstractions/base>
          include <abstractions/nameservice>
          include <abstractions/ssl_certs>
          include "${pkgs.apparmorRulesFromClosure {
          name = "lubelogger";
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
          ${cfg.package}/lib/lubelogger/CarCareTracker mrix,
          ${cfg.package}/lib/lubelogger/** mrk,

          # State and working directory: sqlite database, config, uploaded documents
          owner ${dataDir}/{,**} rwk,

          # ASP.NET data protection writes its key ring through a temp file
          owner /tmp/{,**} rwk,

          # .NET runtime: process, cgroup and NUMA discovery, thread names
          @{PROC}/ r,
          @{PROC}/@{pid}/{stat,status,cmdline,maps} rk,
          @{PROC}/@{pid}/{mountinfo,cgroup} r,
          @{PROC}/@{pid}/task/ r,
          @{PROC}/@{pid}/task/*/stat rk,
          @{PROC}/@{pid}/task/*/comm w,
          /sys/devices/system/node/ r,
          /sys/devices/system/cpu/cpu*/cache/index*/{level,size} r,
          # Distro detection
          ${config.environment.etc."os-release".source} rk,
          ${config.environment.etc."lsb-release".source} rk,
          ${config.environment.etc.issue.source} rk,
          /etc/ r,
          # The runtime probes for a controlling terminal and its LTTng tracing provider
          deny /dev/tty rw,
          deny /dev/shm/lttng-ust-** rwk,

          network inet stream,
          network inet6 stream,
          network inet dgram,
          network inet6 dgram,

          include if exists <local/lubelogger>
        }
      '';
    };

    systemd.services.lubelogger.serviceConfig.AppArmorProfile = lib.mkIf (config.security.apparmor.policies.lubelogger.state != "disable") (lib.mkDefault "lubelogger");
  };
}
