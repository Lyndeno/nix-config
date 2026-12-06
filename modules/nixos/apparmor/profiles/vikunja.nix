# Draft for nixos/modules/services/web-apps/vikunja.nix. The profile has no
# attachment path and is applied with the unit's AppArmorProfile=: the `vikunja`
# admin CLI is the same binary and must not be confined as the daemon. Covers
# sqlite and a postgres/mysql server over TCP or a unix socket.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.vikunja;
  exe = "${cfg.package}/bin/vikunja";
in {
  config = lib.mkIf (cfg.enable && config.security.apparmor.enable) {
    security.apparmor.policies.vikunja = {
      state = lib.mkDefault config.security.apparmorProfiles.defaultState;
      profile = ''
        abi <abi/4.0>,
        include <tunables/global>

        profile vikunja flags=(attach_disconnected) {
          include <abstractions/base>
          include <abstractions/nameservice>
          include <abstractions/ssl_certs>
          include "${pkgs.apparmorRulesFromClosure {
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
        } [cfg.package]}"

          ${exe} mr,
          ${config.environment.etc."vikunja/config.yaml".source} r,

          # StateDirectory (DynamicUser keeps the real dir under private/): sqlite
          # database, uploaded files
          owner /var/lib/private/vikunja/{,**} rwk,
          owner /var/lib/vikunja/{,**} rwk,

          # HTTP in, SMTP, webhooks and database servers out
          network inet stream,
          network inet6 stream,
          network inet dgram,
          network inet6 dgram,
          ${lib.optionalString (cfg.database.type == "postgres" && lib.hasPrefix "/" cfg.database.host) "${cfg.database.host}/** rw,"}
          ${lib.optionalString (cfg.database.type == "mysql" && lib.hasPrefix "/" cfg.database.host) "${cfg.database.host} rw,"}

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
    };

    # A disabled policy is not loaded, and a missing profile would fail the unit.
    systemd.services.vikunja.serviceConfig.AppArmorProfile = lib.mkIf (config.security.apparmor.policies.vikunja.state != "disable") (lib.mkDefault "vikunja");
  };
}
