# Draft for nixos/modules/services/misc/servarr/prowlarr.nix and the prowlarr
# package, following transmission's split. The package carries the profile for
# everything fixed and ends with `include if exists <local/prowlarr>`; the
# module fills that hook with the data directory and the system's os-release
# files. The profile has no attachment path and is applied with the unit's
# AppArmorProfile=, so it also covers nixarr's own prowlarr unit (a different
# user and data directory). The data directory is taken from the unit's -data=
# argument. With a custom services.prowlarr.dataDir it is a bind mount over
# /var/lib/private/prowlarr, and the kernel checks the path as seen inside the
# unit's mount namespace.
{
  config,
  lib,
  ...
}: let
  cfg = config.services.prowlarr;
  dataDir = lib.removeSuffix "/" (builtins.head (builtins.match ".* -data=([^ ]+).*" (lib.last (lib.toList config.systemd.services.prowlarr.serviceConfig.ExecStart))));
in {
  # Stands in for an `apparmor` output on the package: a passthru derivation
  # keeps the package's own output paths, so nothing is rebuilt.
  config = lib.mkMerge [
    {
      nixpkgs.overlays = [
        (final: prev: {
          prowlarr =
            lib.extendDerivation true {
              apparmor = final.writeTextDir "prowlarr" ''
                abi <abi/4.0>,
                include <tunables/global>

                profile prowlarr flags=(attach_disconnected) {
                  include <abstractions/base>
                  include <abstractions/nameservice>
                  include <abstractions/ssl_certs>
                  include "${final.apparmorRulesFromClosure {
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
                } [prev.prowlarr]}"

                  # makeWrapper-style script -> .NET apphost
                  ${lib.getExe prev.prowlarr} r,
                  ${final.bash}/bin/bash ix,
                  ${prev.prowlarr}/lib/prowlarr/Prowlarr mrix,
                  ${prev.prowlarr}/lib/prowlarr/** mrk,

                  # DynamicUser keeps the real StateDirectory under private/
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
            }
            prev.prowlarr;
        })
      ];
    }
    (lib.mkIf (cfg.enable && config.security.apparmor.enable) {
      assertions = [
        {
          assertion = cfg.package ? apparmor;
          message = "services.prowlarr.package has no `apparmor` attribute; the prowlarr AppArmor profile needs the package from pkgs.prowlarr.";
        }
      ];

      security.apparmor.policies.prowlarr = {
        state = lib.mkDefault config.security.apparmorProfiles.defaultState;
        profile = ''
          include "${cfg.package.apparmor}/prowlarr"
        '';
      };

      security.apparmor.includes."local/prowlarr" = ''
        # State: sqlite database, config.xml, logs, backups
        owner ${dataDir}/{,**} rwk,
        # Distro detection
        ${config.environment.etc."os-release".source} rk,
        ${config.environment.etc."lsb-release".source} rk,
        ${config.environment.etc.issue.source} rk,
      '';

      systemd.services.prowlarr.serviceConfig.AppArmorProfile = lib.mkIf (config.security.apparmor.policies.prowlarr.state != "disable") (lib.mkDefault "prowlarr");
    })
  ];
}
