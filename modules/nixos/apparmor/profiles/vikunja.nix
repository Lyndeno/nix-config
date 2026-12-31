# Draft for nixos/modules/services/web-apps/vikunja.nix and the vikunja package,
# following transmission's split. The package carries the profile for everything
# fixed and ends with `include if exists <local/vikunja>`; the module fills that
# hook with its config file and database socket. The profile has no attachment
# path and is applied with the unit's AppArmorProfile=: the `vikunja` admin CLI
# is the same binary and must not be confined as the daemon. Covers sqlite and a
# postgres/mysql server over TCP or a unix socket.
{
  config,
  lib,
  ...
}: let
  cfg = config.services.vikunja;
in {
  # Stands in for an `apparmor` output on the package: a passthru derivation
  # keeps the package's own output paths, so nothing is rebuilt.
  config = lib.mkMerge [
    {
      nixpkgs.overlays = [
        (final: prev: {
          vikunja =
            lib.extendDerivation true {
              apparmor = final.writeTextDir "vikunja" ''
                abi <abi/4.0>,
                include <tunables/global>

                profile vikunja flags=(attach_disconnected) {
                  include <abstractions/base>
                  include <abstractions/nameservice>
                  include <abstractions/ssl_certs>
                  include "${final.apparmorRulesFromClosure {
                  name = "vikunja";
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
                } [prev.vikunja]}"

                  ${prev.vikunja}/bin/vikunja mr,

                  # StateDirectory (DynamicUser keeps the real dir under private/): sqlite
                  # database, uploaded files
                  owner /var/lib/private/vikunja/{,**} rwk,
                  owner /var/lib/vikunja/{,**} rwk,

                  # HTTP in, SMTP, webhooks and database servers out
                  network inet stream,
                  network inet6 stream,
                  network inet dgram,
                  network inet6 dgram,

                  # Go runtime and net package
                  @{PROC}/sys/net/core/somaxconn r,
                  @{PROC}/@{pid}/{cgroup,mountinfo,uid_map} r,
                  # goimports cache dir, created at start
                  owner /tmp/goimports/{,**} rw,
                  /sys/fs/cgroup/**/cpu.max r,
                  /sys/kernel/mm/transparent_hugepage/hpage_pmd_size r,
                  include if exists <local/vikunja>
                }
              '';
            }
            prev.vikunja;
        })
      ];
    }
    (lib.mkIf (cfg.enable && config.security.apparmor.enable) {
      assertions = [
        {
          assertion = cfg.package ? apparmor;
          message = "services.vikunja.package has no `apparmor` attribute; the vikunja AppArmor profile needs the package from pkgs.vikunja.";
        }
      ];

      security.apparmor.policies.vikunja = {
        state = lib.mkDefault config.security.apparmorProfiles.defaultState;
        profile = ''
          include "${cfg.package.apparmor}/vikunja"
        '';
      };

      security.apparmor.includes."local/vikunja" = ''
        ${config.environment.etc."vikunja/config.yaml".source} r,
        ${lib.optionalString (cfg.database.type == "postgres" && lib.hasPrefix "/" cfg.database.host) "${cfg.database.host}/** rw,"}
        ${lib.optionalString (cfg.database.type == "mysql" && lib.hasPrefix "/" cfg.database.host) "${cfg.database.host} rw,"}
      '';

      # A disabled policy is not loaded, and a missing profile would fail the unit.
      systemd.services.vikunja.serviceConfig.AppArmorProfile = lib.mkIf (config.security.apparmor.policies.vikunja.state != "disable") (lib.mkDefault "vikunja");
    })
  ];
}
