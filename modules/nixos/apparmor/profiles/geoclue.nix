# Draft for nixos/modules/services/desktops/geoclue2.nix. Source-specific rules
# follow the module's enable* options. D-Bus rules are inert until
# services.dbus.apparmor = "enabled".
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.geoclue2;
  libexec = "${cfg.package}/libexec";
in {
  config = lib.mkIf (cfg.enable && config.security.apparmor.enable) {
    security.apparmor.policies.geoclue = {
      state = lib.mkDefault config.security.apparmorProfiles.defaultState;
      profile = ''
        abi <abi/4.0>,
        include <tunables/global>

        profile geoclue ${libexec}/geoclue flags=(attach_disconnected) {
          include <abstractions/base>
          include <abstractions/nameservice>
          include <abstractions/ssl_certs>
          include <abstractions/dbus-strict>
          include "${pkgs.apparmorRulesFromClosure {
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
        } [cfg.package]}"

          # makeBinaryWrapper -> real daemon, then no further exec
          ${libexec}/geoclue mr,
          ${libexec}/.geoclue-wrapped mrix,

          ${config.environment.etc."geoclue/geoclue.conf".source} r,
          ${lib.optionalString cfg.enableStatic "/etc/geolocation r,"}
          # g_get_os_info() for the web sources' User-Agent
          ${config.environment.etc."os-release".source} r,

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
          include if exists <local/geoclue>
        }
      '';
    };
  };
}
