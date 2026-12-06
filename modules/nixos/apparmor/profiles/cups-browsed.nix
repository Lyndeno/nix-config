# Draft for nixos/modules/services/printing/cupsd.nix. Rules follow
# services.printing.browsedConf and services.avahi.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.printing;
  exe = "${cfg.browsed.package}/bin/cups-browsed";
in {
  config = lib.mkIf (cfg.enable && cfg.browsed.enable && config.security.apparmor.enable) {
    security.apparmor.policies.cups-browsed = {
      state = lib.mkDefault config.security.apparmorProfiles.defaultState;
      profile = ''
        abi <abi/4.0>,
        include <tunables/global>

        profile cups-browsed ${exe} flags=(attach_disconnected) {
          include <abstractions/base>
          include <abstractions/nameservice>
          include "${pkgs.apparmorRulesFromClosure {
          name = "cups-browsed";
          # Default rules minus libexec ix: the backend dir holds helpers cupsd runs.
          baseRules = [
            "$path r"
            "$path/etc/** r"
            "$path/share/** mr"
            "$path/lib/**.so* mr"
            "$path/lib64/**.so* mr"
            "$path/lib/** r"
            "$path/lib64/** r"
          ];
        } [cfg.browsed.package]}"

          ${exe} mr,

          # Browse-time probing: ippfind runs `echo` for each match
          ${cfg.package}/bin/ippfind ix,
          ${pkgs.coreutils}/bin/coreutils ix,

          # /etc/cups -> /var/lib/cups -> generated config in the store
          /etc/cups/ r,
          /etc/cups/** r,
          /var/lib/cups/{,**} r,
          /nix/store/*-client.conf/etc/cups/client.conf r,
          /nix/store/*-cups-browsed.conf/etc/cups/cups-browsed.conf r,

          /run/cups/cups.sock rw,
          # Remote-queue state, rewritten as printers come and go
          /var/cache/cups/{,**} rwk,
          # libcups temp files (generated PPDs)
          owner /tmp/[0-9a-f]* rwk,
        ${lib.optionalString config.services.avahi.enable ''
          /run/avahi-daemon/socket rw,
        ''}
          network unix stream,
          network inet stream,
          network inet6 stream,
          network inet dgram,
          network inet6 dgram,
          network netlink raw,

          include if exists <local/cups-browsed>
        }
      '';
    };
  };
}
