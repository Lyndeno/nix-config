# Draft for nixos/modules/services/desktops/geoclue2.nix and the geoclue2
# package, following transmission's split. The package carries the profile for
# everything fixed and ends with `include if exists <local/geoclue>`; the module
# fills that hook with what follows its options. D-Bus rules are inert until
# services.dbus.apparmor = "enabled".
{
  config,
  lib,
  ...
}: let
  cfg = config.services.geoclue2;
in {
  # Stands in for an `apparmor` output on the package: a passthru derivation
  # keeps the package's own output paths, so nothing is rebuilt.
  config = lib.mkMerge [
    {
      nixpkgs.overlays = [
        (final: prev: let
          withApparmor = pkg:
            lib.extendDerivation true {
              # The module overrides the package (withDemoAgent), which would drop
              # passthru: carry it, and the profile, to the overridden package.
              override = args: withApparmor (pkg.override args);
              apparmor = final.writeTextDir "geoclue" ''
                abi <abi/4.0>,
                include <tunables/global>

                profile geoclue ${pkg}/libexec/geoclue flags=(attach_disconnected) {
                  include <abstractions/base>
                  include <abstractions/nameservice>
                  include <abstractions/ssl_certs>
                  include <abstractions/dbus-strict>
                  include "${final.apparmorRulesFromClosure {
                  name = "geoclue";
                  # Default rules minus libexec ix: libexec also holds the demo agent.
                  baseRules = [
                    "$path r"
                    "$path/etc/** r"
                    "$path/share/** mr"
                    "$path/lib/**.so* mr"
                    "$path/lib64/**.so* mr"
                    "$path/lib/** r"
                    "$path/lib64/** r"
                  ];
                } [pkg]}"

                  # makeBinaryWrapper -> real daemon, then no further exec
                  ${pkg}/libexec/geoclue mr,
                  ${pkg}/libexec/.geoclue-wrapped mrix,

                  # StateDirectory, also $HOME (XDG cache)
                  owner /var/lib/geoclue/{,**} rwk,

                  # Identifies sandboxed (flatpak) clients from the caller's cgroup
                  @{PROC}/@{pids}/cgroup r,

                  network inet stream,
                  network inet6 stream,
                  network inet dgram,
                  network inet6 dgram,
                  # GNetworkMonitor's netlink backend
                  network netlink raw,

                  /run/dbus/system_bus_socket rw,
                  dbus bind bus=system name=org.freedesktop.GeoClue2,
                  dbus (send, receive) bus=system path=/org/freedesktop/GeoClue2{,/**},
                  dbus send bus=system path=/org/freedesktop/DBus
                       interface=org.freedesktop.DBus
                       member={GetConnectionUnixUser,GetConnectionUnixProcessID,GetConnectionCredentials}
                       peer=(name=org.freedesktop.DBus),

                  include if exists <local/geoclue>
                }
              '';
            }
            pkg;
        in {
          geoclue2 = withApparmor prev.geoclue2;
        })
      ];
    }
    (lib.mkIf (cfg.enable && config.security.apparmor.enable) {
      assertions = [
        {
          assertion = cfg.package ? apparmor;
          message = "services.geoclue2.package has no `apparmor` attribute; the geoclue AppArmor profile needs the package from pkgs.geoclue2.";
        }
      ];

      security.apparmor.policies.geoclue = {
        state = lib.mkDefault config.security.apparmorProfiles.defaultState;
        profile = ''
          include "${cfg.package.apparmor}/geoclue"
        '';
      };

      # Source-specific rules follow the module's enable* options.
      security.apparmor.includes."local/geoclue" = ''
        ${config.environment.etc."geoclue/geoclue.conf".source} r,
        ${lib.optionalString cfg.enableStatic "/etc/geolocation r,"}
        # g_get_os_info() for the web sources' User-Agent
        ${config.environment.etc."os-release".source} r,
        ${lib.optionalString cfg.enableWifi ''
          # Wi-Fi BSSIDs from wpa_supplicant
          dbus (send, receive) bus=system path=/fi/w1/wpa_supplicant1{,/**},
        ''}
        ${lib.optionalString (cfg.enable3G || cfg.enableCDMA || cfg.enableModemGPS) ''
          dbus (send, receive) bus=system path=/org/freedesktop/ModemManager1{,/**},
        ''}
        ${lib.optionalString cfg.enableNmea ''
          # NMEA sources discovered on the LAN through avahi
          dbus (send, receive) bus=system path=/{,Client*/**}
               interface=org.freedesktop.Avahi.*,
          dbus send bus=system path=/ interface=org.freedesktop.Avahi.Server
               peer=(name=org.freedesktop.Avahi),
        ''}
      '';
    })
  ];
}
