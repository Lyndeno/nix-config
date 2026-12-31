# Draft for nixos/modules/services/networking/iwd.nix and the iwd package,
# following transmission's split. The package carries the profile for everything
# fixed and ends with `include if exists <local/iwd>`; the module fills that
# hook with what depends on its options. D-Bus rules are inert until
# services.dbus.apparmor = "enabled".
{
  config,
  lib,
  ...
}: let
  cfg = config.networking.wireless.iwd;
  netconfig = cfg.settings.General.EnableNetworkConfiguration or false;
in {
  # Stands in for an `apparmor` output on the package: a passthru derivation
  # keeps the package's own output paths, so nothing is rebuilt.
  config = lib.mkMerge [
    {
      nixpkgs.overlays = [
        (final: prev: {
          iwd =
            lib.extendDerivation true {
              apparmor = final.writeTextDir "iwd" ''
                abi <abi/4.0>,
                include <tunables/global>

                profile iwd ${prev.iwd}/libexec/iwd flags=(attach_disconnected) {
                  include <abstractions/base>
                  include <abstractions/dbus-strict>
                  include "${final.apparmorRulesFromClosure {
                  name = "iwd";
                  # Default rules minus libexec ix: iwd never execs anything.
                  baseRules = [
                    "$path r"
                    "$path/etc/** r"
                    "$path/share/** mr"
                    "$path/lib/**.so* mr"
                    "$path/lib64/**.so* mr"
                    "$path/lib/** r"
                    "$path/lib64/** r"
                  ];
                } [prev.iwd]}"

                  capability net_admin,
                  capability net_raw,
                  capability net_bind_service,

                  ${prev.iwd}/libexec/iwd mr,

                  /etc/iwd/{,**} r,

                  # StateDirectory: known networks, including their PSKs
                  /var/lib/iwd/{,**} rwk,

                  /dev/rfkill rw,

                  # Hardware lookups and rfkill index; vendor names come from the udev hwdb
                  /etc/udev/hwdb.bin r,
                  /sys/class/ieee80211/ r,
                  /sys/class/rfkill/ r,
                  /sys/devices/** r,

                  # nl80211 and rtnetlink, kernel crypto API
                  network netlink raw,
                  network netlink dgram,
                  network alg seqpacket,

                  /run/dbus/system_bus_socket rw,
                  dbus bind bus=system name=net.connman.iwd,
                  dbus (send, receive) bus=system path=/ interface=org.freedesktop.DBus.ObjectManager,
                  dbus (send, receive) bus=system path=/net/connman/iwd{,/**},
                  dbus send bus=system path=/org/freedesktop/DBus
                       interface=org.freedesktop.DBus
                       member={GetConnectionUnixUser,GetConnectionUnixProcessID,GetConnectionCredentials}
                       peer=(name=org.freedesktop.DBus),
                  # Passphrase agents of iwctl and desktop clients
                  dbus send bus=system path=/**/agent{,/**} interface=net.connman.iwd.Agent,
                  # General.NameResolvingService = systemd
                  dbus send bus=system path=/org/freedesktop/resolve1
                       interface=org.freedesktop.resolve1.Manager
                       peer=(name=org.freedesktop.resolve1),

                  include if exists <local/iwd>
                }
              '';
            }
            prev.iwd;
        })
      ];
    }
    (lib.mkIf (cfg.enable && config.security.apparmor.enable) {
      assertions = [
        {
          assertion = cfg.package ? apparmor;
          message = "networking.wireless.iwd.package has no `apparmor` attribute; the iwd AppArmor profile needs the package from pkgs.iwd.";
        }
      ];

      security.apparmor.policies.iwd = {
        state = lib.mkDefault config.security.apparmorProfiles.defaultState;
        profile = ''
          include "${cfg.package.apparmor}/iwd"
        '';
      };

      security.apparmor.includes."local/iwd" = ''
        ${config.environment.etc."iwd/main.conf".source} r,
        ${config.environment.etc."udev/hwdb.bin".source} r,
        ${lib.optionalString netconfig ''
          # Built-in DHCP client and per-interface IPv6 sysctls
          network inet dgram,
          network inet6 dgram,
          network packet dgram,
          network packet raw,
          @{PROC}/sys/net/ipv{4,6}/conf/*/* rw,
        ''}
      '';
    })
  ];
}
