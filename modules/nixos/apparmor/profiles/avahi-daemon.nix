# Draft for nixos/modules/services/networking/avahi-daemon.nix and the avahi
# package, following transmission's split. The package carries the profile for
# everything fixed and ends with `include if exists <local/avahi-daemon>`; the
# module fills that hook with what depends on its options. avahi-daemon starts
# as root, chroots into /run/avahi-daemon and drops to the avahi user, so one
# profile covers both phases. D-Bus rules are inert until
# services.dbus.apparmor = "enabled".
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.avahi;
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
in {
  # Stands in for an `apparmor` output on the package: a passthru derivation
  # keeps the package's own output paths, so nothing is rebuilt.
  config = lib.mkMerge [
    {
      nixpkgs.overlays = [
        (final: prev: {
          avahi =
            lib.extendDerivation true {
              # sbin is a symlink to bin; AppArmor attaches on the resolved path.
              apparmor = final.writeTextDir "avahi-daemon" ''
                abi <abi/4.0>,
                include <tunables/global>

                profile avahi-daemon ${prev.avahi}/bin/avahi-daemon flags=(attach_disconnected) {
                  include <abstractions/base>
                  include <abstractions/nameservice>
                  /etc/machine-id r,
                  include <abstractions/dbus-strict>
                  include "${final.apparmorRulesFromClosure {
                  name = "avahi-daemon";
                  # libsystemd is dlopen()ed.
                  inherit baseRules;
                } [prev.avahi (lib.getLib final.systemd)]}"

                  ${prev.avahi}/bin/avahi-daemon mr,

                  /etc/resolv.conf r,

                  capability sys_chroot,
                  capability setuid,
                  capability setgid,

                  # -f <generated avahi-daemon.conf>
                  /nix/store/*-avahi-daemon.conf r,
                  /etc/avahi/ r,
                  /etc/avahi/{avahi.hosts,hosts} r,
                  /etc/avahi/services/ r,
                  /etc/avahi/services/*.service r,
                  /nix/store/*.service r,

                  # Control socket and pid file, created before the chroot
                  /run/avahi-daemon/ rw,
                  /run/avahi-daemon/{pid,socket} rwk,

                  network inet dgram,
                  network inet6 dgram,
                  network inet stream,
                  network inet6 stream,
                  network unix stream,
                  # Interface and address monitoring
                  network netlink dgram,

                  /run/dbus/system_bus_socket rw,
                  dbus bind bus=system name=org.freedesktop.Avahi,
                  dbus (send, receive) bus=system path=/{,Client*/**}
                       interface=org.freedesktop.Avahi.*,
                  dbus send bus=system path=/org/freedesktop/DBus
                       interface=org.freedesktop.DBus
                       member={GetConnectionUnixUser,GetConnectionUnixProcessID,GetConnectionCredentials}
                       peer=(name=org.freedesktop.DBus),

                  include if exists <local/avahi-daemon>
                }
              '';
            }
            prev.avahi;
        })
      ];
    }
    (lib.mkIf (cfg.enable && config.security.apparmor.enable) {
      assertions = [
        {
          assertion = cfg.package ? apparmor;
          message = "services.avahi.package has no `apparmor` attribute; the avahi-daemon AppArmor profile needs the package from pkgs.avahi.";
        }
      ];

      security.apparmor.policies.avahi-daemon = {
        state = lib.mkDefault config.security.apparmorProfiles.defaultState;
        profile = ''
          include "${cfg.package.apparmor}/avahi-daemon"
        '';
      };

      # nss-mdns is dlopen()ed, only when enabled.
      security.apparmor.includes."local/avahi-daemon" = lib.optionalString (cfg.nssmdns4 || cfg.nssmdns6) ''
        include "${pkgs.apparmorRulesFromClosure {
          name = "avahi-daemon-nssmdns";
          inherit baseRules;
        } [pkgs.nssmdns]}"
      '';
    })
  ];
}
