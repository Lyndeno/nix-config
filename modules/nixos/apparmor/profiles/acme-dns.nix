# Draft for nixos/modules/services/networking/acme-dns.nix (or an `apparmor`
# output on the package). Written for the sqlite engine; postgres only needs
# the network rules that are already here.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.acme-dns;
  exe = "${cfg.package}/bin/acme-dns";
  # The module keeps the generated toml private; upstream this is its `format.generate` output.
  settingsFile = builtins.head (builtins.match ".* -c (.*)" (lib.last config.systemd.services.acme-dns.serviceConfig.ExecStart));
in {
  config = lib.mkIf (cfg.enable && config.security.apparmor.enable) {
    security.apparmor.policies.acme-dns = {
      state = lib.mkDefault config.security.apparmorProfiles.defaultState;
      profile = ''
        abi <abi/4.0>,
        include <tunables/global>

        profile acme-dns ${exe} flags=(attach_disconnected) {
          include <abstractions/base>
          include <abstractions/nameservice>
          include <abstractions/ssl_certs>
          include "${pkgs.apparmorRulesFromClosure {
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
        } [cfg.package]}"

          ${exe} mr,
          ${settingsFile} r,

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
    };
  };
}
