# Draft for nixos/modules/services/web-apps/lubelogger.nix and the lubelogger
# package, following transmission's split. The package carries the profile for
# everything fixed and ends with `include if exists <local/lubelogger>`; the
# module fills that hook with what depends on its options and the system. The
# profile has no attachment path and is applied with the unit's AppArmorProfile=.
{
  config,
  lib,
  ...
}: let
  cfg = config.services.lubelogger;
  dataDir = "/var/lib/${cfg.dataDir}";
in {
  # Stands in for an `apparmor` output on the package: a passthru derivation
  # keeps the package's own output paths, so nothing is rebuilt.
  config = lib.mkMerge [
    {
      nixpkgs.overlays = [
        (final: prev: {
          lubelogger =
            lib.extendDerivation true {
              apparmor = final.writeTextDir "lubelogger" ''
                abi <abi/4.0>,
                include <tunables/global>

                profile lubelogger flags=(attach_disconnected) {
                  include <abstractions/base>
                  include <abstractions/nameservice>
                  include <abstractions/ssl_certs>
                  include "${final.apparmorRulesFromClosure {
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
                } [prev.lubelogger]}"

                  # makeWrapper-style script -> .NET apphost
                  ${lib.getExe prev.lubelogger} r,
                  ${final.bash}/bin/bash ix,
                  ${prev.lubelogger}/lib/lubelogger/CarCareTracker mrix,
                  ${prev.lubelogger}/lib/lubelogger/** mrk,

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
            }
            prev.lubelogger;
        })
      ];
    }
    (lib.mkIf (cfg.enable && config.security.apparmor.enable) {
      assertions = [
        {
          assertion = cfg.package ? apparmor;
          message = "services.lubelogger.package has no `apparmor` attribute; the lubelogger AppArmor profile needs the package from pkgs.lubelogger.";
        }
      ];

      security.apparmor.policies.lubelogger = {
        state = lib.mkDefault config.security.apparmorProfiles.defaultState;
        profile = ''
          include "${cfg.package.apparmor}/lubelogger"
        '';
      };

      security.apparmor.includes."local/lubelogger" = ''
        # State and working directory: sqlite database, config, uploaded documents
        owner ${dataDir}/{,**} rwk,
        # Distro detection
        ${config.environment.etc."os-release".source} rk,
        ${config.environment.etc."lsb-release".source} rk,
        ${config.environment.etc.issue.source} rk,
      '';

      systemd.services.lubelogger.serviceConfig.AppArmorProfile = lib.mkIf (config.security.apparmor.policies.lubelogger.state != "disable") (lib.mkDefault "lubelogger");
    })
  ];
}
