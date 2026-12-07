# Draft for nixos/modules/services/networking/syncthing.nix and the syncthing
# package, following transmission's split. The package carries the profile for
# everything fixed (closure, runtime reads, sockets) and ends with
# `include if exists <local/syncthing>`; the module fills that hook with what
# depends on its options. The profile has no attachment path and is applied with
# the unit's AppArmorProfile=: the `syncthing` CLI is the same binary and must
# not be confined as the daemon.
# Folders added in the web GUI are not known to Nix: grant them in
# /etc/apparmor.d/local/syncthing (or declare them in settings.folders).
{
  config,
  lib,
  ...
}: let
  cfg = config.services.syncthing;
  folderPaths = lib.pipe cfg.settings.folders [
    builtins.attrValues
    (builtins.filter (f: f.enable))
    (map (f: lib.replaceStrings ["~/"] ["${cfg.dataDir}/"] f.path))
  ];
  isUnixGui = lib.hasPrefix "unix://" cfg.guiAddress;
in {
  # Stands in for an `apparmor` output on the package: a passthru derivation
  # keeps the package's own output paths, so nothing is rebuilt.
  config = lib.mkMerge [
    {
      nixpkgs.overlays = [
        (final: prev: {
          syncthing =
            lib.extendDerivation true {
              apparmor = final.writeTextDir "syncthing" ''
                abi <abi/4.0>,
                include <tunables/global>

                profile syncthing flags=(attach_disconnected) {
                  include <abstractions/base>
                  include <abstractions/nameservice>
                  include <abstractions/ssl_certs>
                  include "${final.apparmorRulesFromClosure {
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
                } [prev.syncthing]}"

                  # Re-executes itself (monitor and child)
                  ${lib.getExe prev.syncthing} mrix,

                  # Local and global discovery, relays, sync
                  network inet stream,
                  network inet6 stream,
                  network inet dgram,
                  network inet6 dgram,
                  # Interface list for local discovery
                  network netlink raw,

                  # Go runtime
                  @{PROC}/sys/kernel/osrelease r,
                  @{PROC}/sys/net/core/somaxconn r,
                  @{PROC}/@{pid}/{cgroup,mountinfo} r,
                  /sys/fs/cgroup/**/cpu.max r,
                  /sys/kernel/mm/transparent_hugepage/hpage_pmd_size r,

                  include if exists <local/syncthing>
                }
              '';
            }
            prev.syncthing;
        })
      ];
    }
    (lib.mkIf (cfg.enable && config.security.apparmor.enable) {
      assertions = [
        {
          assertion = cfg.package ? apparmor;
          message = "services.syncthing.package has no `apparmor` attribute; the syncthing AppArmor profile needs the package from pkgs.syncthing.";
        }
      ];

      security.apparmor.policies.syncthing = {
        state = lib.mkDefault config.security.apparmorProfiles.defaultState;
        profile = ''
          include "${cfg.package.apparmor}/syncthing"
        '';
      };

      security.apparmor.includes."local/syncthing" = ''
        # Config, keys and database
        owner ${cfg.configDir}/{,**} rwk,
        owner ${cfg.databaseDir}/{,**} rwk,
        # Synced folders: content, temp files, xattrs and hard links (files may belong to other users)
        ${lib.concatMapStringsSep "\n" (p: "${p}/{,**} rwkl,") folderPaths}
        # Folders created on first sync need their parent
        owner ${cfg.dataDir}/ r,
        ${lib.optionalString isUnixGui "owner ${lib.removePrefix "unix://" cfg.guiAddress} rw,"}
      '';

      # Applied to the daemon only, not to `syncthing cli`/`generate` or syncthing-init.
      systemd.services.syncthing.serviceConfig.AppArmorProfile = lib.mkIf (config.security.apparmor.policies.syncthing.state != "disable") (lib.mkDefault "syncthing");
    })
  ];
}
