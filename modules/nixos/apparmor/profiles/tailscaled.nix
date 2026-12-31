# Draft for nixos/modules/services/networking/tailscale.nix and the tailscale
# package, following transmission's split. The package carries the profile for
# everything fixed (closure, helpers, sockets, runtime reads) and ends with
# `include if exists <local/tailscaled>`; the module fills that hook with what
# depends on its options (D-Bus, openresolv, os-release). The profile has no
# attachment path and is applied with the unit's AppArmorProfile=: the `tailscale`
# CLI is the same binary and must not be confined as the daemon. Helpers are the
# ones the module puts on the unit's path plus those the package wrapper adds to
# PATH. D-Bus rules are inert until services.dbus.apparmor = "enabled".
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.tailscale;
  resolvconf = config.networking.resolvconf;
  withDbus = config.services.resolved.enable || config.networking.networkmanager.enable;
in {
  # Stands in for an `apparmor` output on the package: a passthru derivation
  # keeps the package's own output paths, so nothing is rebuilt.
  config = lib.mkMerge [
    {
      nixpkgs.overlays = [
        (final: prev: {
          tailscale =
            lib.extendDerivation true {
              apparmor = final.writeTextDir "tailscaled" ''
                abi <abi/4.0>,
                include <tunables/global>

                profile tailscaled flags=(attach_disconnected) {
                  include <abstractions/base>
                  include <abstractions/nameservice>
                  include <abstractions/ssl_certs>
                  include "${final.apparmorRulesFromClosure {
                  name = "tailscaled";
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
                } [prev.tailscale final.iproute2 final.iptables final.procps final.getent final.kmod final.systemd]}"

                  # makeWrapper script -> real daemon
                  ${prev.tailscale}/bin/tailscaled mr,
                  ${prev.tailscale}/bin/.tailscaled-wrapped mrix,
                  ${final.bash}/bin/bash ix,

                  # Helpers: routes and rules, netfilter, process list, user shells,
                  # v6nat check, logged-in users
                  ${final.iproute2}/bin/* ix,
                  ${final.iptables}/bin/* ix,
                  ${final.procps}/bin/ps ix,
                  ${final.getent}/bin/getent ix,
                  ${final.kmod}/bin/* ix,
                  ${final.systemd}/bin/loginctl ix,

                  / r,
                  # DMI and mounts feed the node's host info
                  /sys/devices/virtual/dmi/id/{sys_vendor,product_name,bios_vendor} r,
                  @{PROC}/@{pid}/mounts r,
                  # systemd-resolved stub, read to pick the DNS manager
                  /run/systemd/resolve/stub-resolv.conf r,

                  capability net_admin,
                  capability net_raw,
                  capability net_bind_service,

                  network inet stream,
                  network inet6 stream,
                  network inet dgram,
                  network inet6 dgram,
                  network inet raw,
                  network inet6 raw,
                  network netlink raw,
                  network packet raw,

                  /dev/net/tun rw,
                  /dev/tpmrm0 rw,
                  # Go and the helper shells probe for a controlling terminal
                  deny /dev/tty rw,

                  owner /var/lib/tailscale/{,**} rwk,
                  owner /var/cache/tailscale/{,**} rwk,
                  /run/tailscale/{,**} rwk,

                  # Routing, forwarding and IPv6 knobs, interface and process discovery
                  @{PROC}/sys/{,net/,net/**} r,
                  @{PROC}/sys/net/** w,
                  @{PROC}/@{pids}/{stat,cgroup,mountinfo} r,
                  @{PROC}/@{pid}/net/{route,unix,tcp,tcp6,udp,udp6} r,
                  # Port listing maps sockets to owning processes through /proc/*/fd. Reading
                  # other users' fds needs CAP_SYS_PTRACE, which the unit deliberately lacks,
                  # so only same-user (root) processes resolve; the rest show no process name.
                  @{PROC}/ r,
                  @{PROC}/@{pids}/{cmdline,fd/} r,
                  ptrace read,
                  deny capability sys_ptrace,

                  include if exists <local/tailscaled>
                }
              '';
            }
            prev.tailscale;
        })
      ];
    }
    (lib.mkIf (cfg.enable && config.security.apparmor.enable) {
      assertions = [
        {
          assertion = cfg.package ? apparmor;
          message = "services.tailscale.package has no `apparmor` attribute; the tailscaled AppArmor profile needs the package from pkgs.tailscale.";
        }
      ];

      security.apparmor.policies.tailscaled = {
        state = lib.mkDefault config.security.apparmorProfiles.defaultState;
        profile = ''
          include "${cfg.package.apparmor}/tailscaled"
        '';
      };

      security.apparmor.includes."local/tailscaled" = ''
        ${lib.optionalString withDbus "include <abstractions/dbus-strict>"}
        ${lib.optionalString resolvconf.enable ''
          include "${pkgs.apparmorRulesFromClosure {
            name = "tailscaled-resolvconf";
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
          } [resolvconf.package]}"
          # openresolv rewrites /etc/resolv.conf from its state
          ${resolvconf.package}/{bin,sbin}/* rix,
          ${resolvconf.package}/libexec/** r,
          ${pkgs.coreutils}/bin/* ix,
          # try-restart of nscd: reaching systemd would be a root escape
          deny ${pkgs.systemd}/bin/systemctl rx,
          deny /run/current-system/systemd/bin/systemctl rx,
          ${config.environment.etc."resolvconf.conf".source} r,
          /etc/resolv.conf rw,
          /run/resolvconf/{,**} rwk,
        ''}
        # os-release feeds the node's host info
        ${config.environment.etc."os-release".source} r,
        ${lib.optionalString withDbus ''
          /run/dbus/system_bus_socket rw,
          ${lib.optionalString config.services.resolved.enable ''
            dbus send bus=system path=/org/freedesktop/resolve1
                 interface={org.freedesktop.resolve1.Manager,org.freedesktop.DBus.Properties}
                 peer=(name=org.freedesktop.resolve1),
          ''}
          ${lib.optionalString config.networking.networkmanager.enable ''
            dbus send bus=system path=/org/freedesktop/NetworkManager{,/**}
                 peer=(name=org.freedesktop.NetworkManager),
          ''}
        ''}
      '';

      # Applied to the daemon and its ExecStopPost only, not to the CLI. A disabled
      # policy is not loaded, and a missing profile would fail the unit.
      systemd.services.tailscaled.serviceConfig.AppArmorProfile = lib.mkIf (config.security.apparmor.policies.tailscaled.state != "disable") (lib.mkDefault "tailscaled");
    })
  ];
}
