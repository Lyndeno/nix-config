# Draft for nixos/modules/services/networking/acme-dns.nix and the acme-dns
# package, following transmission's split. The package carries the profile for
# everything fixed and ends with `include if exists <local/acme-dns>`; the
# module fills that hook with its generated config file. Written for the sqlite
# engine; postgres only needs the network rules that are already here.
{
  config,
  lib,
  ...
}: let
  cfg = config.services.acme-dns;
  # The module keeps the generated toml private; upstream this is its `format.generate` output.
  settingsFile = builtins.head (builtins.match ".* -c (.*)" (lib.last config.systemd.services.acme-dns.serviceConfig.ExecStart));
in {
  # Stands in for an `apparmor` output on the package: a passthru derivation
  # keeps the package's own output paths, so nothing is rebuilt.
  config = lib.mkMerge [
    {
      nixpkgs.overlays = [
        (final: prev: {
          acme-dns =
            lib.extendDerivation true {
              apparmor = final.writeTextDir "acme-dns" ''
                abi <abi/4.0>,
                include <tunables/global>

                profile acme-dns ${prev.acme-dns}/bin/acme-dns flags=(attach_disconnected) {
                  include <abstractions/base>
                  include <abstractions/nameservice>
                  include <abstractions/ssl_certs>
                  include "${final.apparmorRulesFromClosure {
                  name = "acme-dns";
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
                } [prev.acme-dns]}"

                  ${prev.acme-dns}/bin/acme-dns mr,

                  # StateDirectory (DynamicUser keeps the real dir under private/), also the cwd
                  owner /var/lib/private/acme-dns/{,**} rwk,
                  owner /var/lib/acme-dns/{,**} rwk,

                  # Port 53
                  capability net_bind_service,
                  network inet stream,
                  network inet6 stream,
                  network inet dgram,
                  network inet6 dgram,

                  # Go runtime and net package
                  @{PROC}/sys/net/core/somaxconn r,
                  # Go 1.25+ sizes GOMAXPROCS from the cgroup CPU limit
                  @{PROC}/@{pid}/{cgroup,mountinfo} r,
                  /sys/fs/cgroup/**/cpu.max r,
                  /sys/kernel/mm/transparent_hugepage/hpage_pmd_size r,
                  include if exists <local/acme-dns>
                }
              '';
            }
            prev.acme-dns;
        })
      ];
    }
    (lib.mkIf (cfg.enable && config.security.apparmor.enable) {
      assertions = [
        {
          assertion = cfg.package ? apparmor;
          message = "services.acme-dns.package has no `apparmor` attribute; the acme-dns AppArmor profile needs the package from pkgs.acme-dns.";
        }
      ];

      security.apparmor.policies.acme-dns = {
        state = lib.mkDefault config.security.apparmorProfiles.defaultState;
        profile = ''
          include "${cfg.package.apparmor}/acme-dns"
        '';
      };

      security.apparmor.includes."local/acme-dns" = ''
        ${settingsFile} r,
      '';
    })
  ];
}
