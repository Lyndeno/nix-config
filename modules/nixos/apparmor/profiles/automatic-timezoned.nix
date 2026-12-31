# Draft for nixos/modules/services/system/automatic-timezoned.nix and the
# automatic-timezoned package, following transmission's split. Nothing depends
# on module options, so the package carries the whole profile and ends with
# `include if exists <local/automatic-timezoned>` for host additions.
# D-Bus rules are inert until services.dbus.apparmor = "enabled".
{
  config,
  lib,
  ...
}: let
  cfg = config.services.automatic-timezoned;
in {
  # Stands in for an `apparmor` output on the package: a passthru derivation
  # keeps the package's own output paths, so nothing is rebuilt.
  config = lib.mkMerge [
    {
      nixpkgs.overlays = [
        (final: prev: {
          automatic-timezoned =
            lib.extendDerivation true {
              apparmor = final.writeTextDir "automatic-timezoned" ''
                abi <abi/4.0>,
                include <tunables/global>

                profile automatic-timezoned ${prev.automatic-timezoned}/bin/automatic-timezoned flags=(attach_disconnected) {
                  include <abstractions/base>
                  include <abstractions/dbus-strict>
                  include "${final.apparmorRulesFromClosure {
                  name = "automatic-timezoned";
                  # Default rules minus libexec ix: the daemon never execs.
                  baseRules = [
                    "$path r"
                    "$path/etc/** r"
                    "$path/share/** mr"
                    "$path/lib/**.so* mr"
                    "$path/lib64/**.so* mr"
                    "$path/lib/** r"
                    "$path/lib64/** r"
                  ];
                } [prev.automatic-timezoned]}"

                  ${prev.automatic-timezoned}/bin/automatic-timezoned mr,

                  # Rust std sizes the thread pool from cgroup CPU limits
                  owner @{PROC}/@{pid}/{mountinfo,cgroup} r,
                  /sys/fs/cgroup/{,**/}{cgroup.controllers,cpu.max} r,
                  /sys/fs/cgroup/cpu{,\,cpuacct}/{,**/}cpu.cfs_{period,quota}_us r,

                  /run/dbus/system_bus_socket rw,

                  # GeoClue2: get a client, configure it, start/stop, read locations
                  dbus send bus=system path=/org/freedesktop/GeoClue2/Manager
                       interface=org.freedesktop.GeoClue2.Manager member=GetClient
                       peer=(name=org.freedesktop.GeoClue2),
                  dbus send bus=system path=/org/freedesktop/GeoClue2/Client/**
                       interface=org.freedesktop.GeoClue2.Client member={Start,Stop}
                       peer=(name=org.freedesktop.GeoClue2),
                  dbus send bus=system path=/org/freedesktop/GeoClue2/**
                       interface=org.freedesktop.DBus.Properties member={Get,GetAll,Set}
                       peer=(name=org.freedesktop.GeoClue2),
                  dbus receive bus=system path=/org/freedesktop/GeoClue2/**
                       interface={org.freedesktop.GeoClue2.Client,org.freedesktop.DBus.Properties}
                       member={LocationUpdated,PropertiesChanged},

                  # timedated: SetTimezone only, plus the zbus proxy property cache
                  dbus send bus=system path=/org/freedesktop/timedate1
                       interface=org.freedesktop.timedate1 member=SetTimezone
                       peer=(name=org.freedesktop.timedate1),
                  dbus send bus=system path=/org/freedesktop/timedate1
                       interface=org.freedesktop.DBus.Properties member=GetAll
                       peer=(name=org.freedesktop.timedate1),
                  dbus receive bus=system path=/org/freedesktop/timedate1
                       interface=org.freedesktop.DBus.Properties member=PropertiesChanged,

                  include if exists <local/automatic-timezoned>
                }
              '';
            }
            prev.automatic-timezoned;
        })
      ];
    }
    (lib.mkIf (cfg.enable && config.security.apparmor.enable) {
      assertions = [
        {
          assertion = cfg.package ? apparmor;
          message = "services.automatic-timezoned.package has no `apparmor` attribute; the automatic-timezoned AppArmor profile needs the package from pkgs.automatic-timezoned.";
        }
      ];

      security.apparmor.policies.automatic-timezoned = {
        state = lib.mkDefault config.security.apparmorProfiles.defaultState;
        profile = ''
          include "${cfg.package.apparmor}/automatic-timezoned"
        '';
      };
    })
  ];
}
