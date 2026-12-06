# Draft for nixos/modules/services/networking/iwd.nix. iwd has no
# config-dependent paths, so this could equally live on the package as an
# `apparmor` output. D-Bus rules are inert until services.dbus.apparmor =
# "enabled".
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.networking.wireless.iwd;
  iwd = "${cfg.package}/libexec/iwd";
  netconfig = cfg.settings.General.EnableNetworkConfiguration or false;
in {
  config = lib.mkIf (cfg.enable && config.security.apparmor.enable) {
    security.apparmor.policies.iwd = {
      state = lib.mkDefault config.security.apparmorProfiles.defaultState;
      profile = ''
        abi <abi/4.0>,
        include <tunables/global>

        profile iwd ${iwd} flags=(attach_disconnected) {
          include <abstractions/base>
          include <abstractions/dbus-strict>
          include "${pkgs.apparmorRulesFromClosure {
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
        } [cfg.package]}"

          capability net_admin,
          capability net_raw,
          capability net_bind_service,

          ${iwd} mr,

          ${config.environment.etc."iwd/main.conf".source} r,
          /etc/iwd/{,**} r,

          # StateDirectory: known networks, including their PSKs
          /var/lib/iwd/{,**} rwk,

          /dev/rfkill rw,

          # Hardware lookups and rfkill index; vendor names come from the udev hwdb
          /etc/udev/hwdb.bin r,
          ${config.environment.etc."udev/hwdb.bin".source} r,
          /sys/class/ieee80211/ r,
          /sys/class/rfkill/ r,
          /sys/devices/** r,

          # nl80211 and rtnetlink, kernel crypto API
          network netlink raw,
          network netlink dgram,
          network alg seqpacket,
        ${lib.optionalString netconfig ''
          # Built-in DHCP client and per-interface IPv6 sysctls
          network inet dgram,
          network inet6 dgram,
          network packet dgram,
          network packet raw,
          @{PROC}/sys/net/ipv{4,6}/conf/*/* rw,
        ''}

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
    };
  };
}
