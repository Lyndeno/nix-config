# Draft for nixos/modules/services/networking/syncthing.nix. The profile has no
# attachment path and is applied with the unit's AppArmorProfile=: the
# `syncthing` CLI is the same binary and must not be confined as the daemon.
# Folders added in the web GUI are not known to Nix: grant them in
# /etc/apparmor.d/local/syncthing (or declare them in settings.folders).
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.syncthing;
  exe = lib.getExe cfg.package;
  folderPaths = lib.pipe cfg.settings.folders [
    builtins.attrValues
    (builtins.filter (f: f.enable))
    (map (f: lib.replaceStrings ["~/"] ["${cfg.dataDir}/"] f.path))
  ];
  isUnixGui = lib.hasPrefix "unix://" cfg.guiAddress;
in {
  config = lib.mkIf (cfg.enable && config.security.apparmor.enable) {
    security.apparmor.policies.syncthing = {
      state = lib.mkDefault config.security.apparmorProfiles.defaultState;
      profile = ''
        abi <abi/4.0>,
        include <tunables/global>

        profile syncthing flags=(attach_disconnected) {
          include <abstractions/base>
          include <abstractions/nameservice>
          include <abstractions/ssl_certs>
          include "${pkgs.apparmorRulesFromClosure {
          name = "syncthing";
          # Default rules minus libexec ix: only syncthing itself is executed.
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

          # Re-executes itself (monitor and child)
          ${exe} mrix,

          # Local and global discovery, relays, sync
          network inet stream,
          network inet6 stream,
          network inet dgram,
          network inet6 dgram,
          # Interface list for local discovery
          network netlink raw,

          # Config, keys and database
          owner ${cfg.configDir}/{,**} rwk,
          owner ${cfg.databaseDir}/{,**} rwk,
          # Synced folders: content, temp files, xattrs and hard links (files may belong to other users)
          ${lib.concatMapStringsSep "\n  " (p: "${p}/{,**} rwkl,") folderPaths}
          # Folders created on first sync need their parent
          owner ${cfg.dataDir}/ r,
        ${lib.optionalString isUnixGui ''
          owner ${lib.removePrefix "unix://" cfg.guiAddress} rw,
        ''}
          # Go runtime
          @{PROC}/sys/kernel/osrelease r,
          @{PROC}/sys/net/core/somaxconn r,
          @{PROC}/@{pid}/{cgroup,mountinfo} r,
          /sys/fs/cgroup/**/cpu.max r,
          /sys/kernel/mm/transparent_hugepage/hpage_pmd_size r,
          include if exists <local/syncthing>
        }
      '';
    };

    # Applied to the daemon only, not to `syncthing cli`/`generate` or syncthing-init.
    systemd.services.syncthing.serviceConfig.AppArmorProfile = lib.mkIf (config.security.apparmor.policies.syncthing.state != "disable") (lib.mkDefault "syncthing");
  };
}
