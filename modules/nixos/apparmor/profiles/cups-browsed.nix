# Draft for nixos/modules/services/printing/cupsd.nix and the cups-browsed
# package, following transmission's split. The package carries the profile for
# everything fixed and ends with `include if exists <local/cups-browsed>`; the
# module fills that hook with what depends on its options. Rules follow
# services.printing.browsedConf and services.avahi.
{
  config,
  lib,
  ...
}: let
  cfg = config.services.printing;
in {
  # Stands in for an `apparmor` output on the package: a passthru derivation
  # keeps the package's own output paths, so nothing is rebuilt.
  config = lib.mkMerge [
    {
      nixpkgs.overlays = [
        (final: prev: {
          cups-browsed =
            lib.extendDerivation true {
              apparmor = final.writeTextDir "cups-browsed" ''
                abi <abi/4.0>,
                include <tunables/global>

                profile cups-browsed ${prev.cups-browsed}/bin/cups-browsed flags=(attach_disconnected) {
                  include <abstractions/base>
                  include <abstractions/nameservice>
                  include "${final.apparmorRulesFromClosure {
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
                } [prev.cups-browsed]}"

                  ${prev.cups-browsed}/bin/cups-browsed mr,

                  # Browse-time probing: ippfind runs `echo` for each match
                  ${final.coreutils}/bin/coreutils ix,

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

                  network unix stream,
                  network inet stream,
                  network inet6 stream,
                  network inet dgram,
                  network inet6 dgram,
                  network netlink raw,

                  include if exists <local/cups-browsed>
                }
              '';
            }
            prev.cups-browsed;
        })
      ];
    }
    (lib.mkIf (cfg.enable && cfg.browsed.enable && config.security.apparmor.enable) {
      assertions = [
        {
          assertion = cfg.browsed.package ? apparmor;
          message = "services.printing.browsed.package has no `apparmor` attribute; the cups-browsed AppArmor profile needs the package from pkgs.cups-browsed.";
        }
      ];

      security.apparmor.policies.cups-browsed = {
        state = lib.mkDefault config.security.apparmorProfiles.defaultState;
        profile = ''
          include "${cfg.browsed.package.apparmor}/cups-browsed"
        '';
      };

      security.apparmor.includes."local/cups-browsed" = ''
        ${cfg.package}/bin/ippfind ix,
        ${lib.optionalString config.services.avahi.enable "/run/avahi-daemon/socket rw,"}
      '';
    })
  ];
}
