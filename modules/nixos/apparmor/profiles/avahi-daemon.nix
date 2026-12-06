# Draft for nixos/modules/services/networking/avahi-daemon.nix. avahi-daemon
# starts as root, chroots into /run/avahi-daemon and drops to the avahi user,
# so one profile covers both phases. D-Bus rules are inert until
# services.dbus.apparmor = "enabled".
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.avahi;
  # sbin is a symlink to bin; AppArmor attaches on the resolved path.
  exe = "${cfg.package}/bin/avahi-daemon";
in {
  config = lib.mkIf (cfg.enable && config.security.apparmor.enable) {
    security.apparmor.policies.avahi-daemon = {
      state = lib.mkDefault config.security.apparmorProfiles.defaultState;
      profile = ''
        abi <abi/4.0>,
        include <tunables/global>

        profile avahi-daemon ${exe} flags=(attach_disconnected) {
          include <abstractions/base>
          include <abstractions/dbus-strict>
          include "${pkgs.apparmorRulesFromClosure {
          name = "avahi-daemon";
          # Default rules minus libexec ix: the daemon never execs. libsystemd and
          # nss-mdns are dlopen()ed.
          baseRules = [
            "$path r"
            "$path/etc/** r"
            "$path/share/** mr"
            "$path/lib/**.so* mr"
            "$path/lib64/**.so* mr"
            "$path/lib/** r"
            "$path/lib64/** r"
          ];
        } ([cfg.package (lib.getLib pkgs.systemd)] ++ lib.optional (cfg.nssmdns4 || cfg.nssmdns6) pkgs.nssmdns)}"

          ${exe} mr,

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
    };
  };
}
