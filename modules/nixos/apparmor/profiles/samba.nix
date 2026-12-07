# Draft for nixos/modules/services/network-filesystems/samba.nix and the samba
# package, following transmission's split. The package carries one profile per
# daemon for everything fixed (closure, capabilities, sockets, state dirs), each
# ending with `include if exists <local/samba-DAEMON>`; the module fills those
# hooks with what depends on its options (smb.conf, nss modules, shares).
# Profiles are applied with the units' AppArmorProfile= (smbd's children, forked
# and setuid()ed to the client or the share's "force user", stay confined).
# Share paths come from services.samba.settings; shares not given there
# ([homes], usershares) need rules in /etc/apparmor.d/local/samba-smbd.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.samba;

  sharePaths = lib.unique (lib.concatMap (s: lib.optional (lib.isAttrs s && s ? path) (toString s.path)) (lib.attrValues (removeAttrs cfg.settings ["global"])));

  # Default rules minus libexec ix: executables are listed by hand in the profiles.
  baseRules = [
    "$path r"
    "$path/etc/** r"
    "$path/share/** mr"
    "$path/lib/**.so* mr"
    "$path/lib64/**.so* mr"
    "$path/lib/** r"
    "$path/lib64/** r"
  ];

  rulesFromClosure = name:
    pkgs.apparmorRulesFromClosure {
      inherit name baseRules;
    }
    config.system.nssModules.list;

  # Everything a daemon needs that depends on the module's options.
  mkLocal = name: extra: ''
    include "${rulesFromClosure "samba-${name}"}"

    ${config.environment.etc."samba/smb.conf".source} r,
    ${extra}'';

  smbdLocal = ''
    # Shares, read and written as the connected user
    ${lib.concatMapStrings (p: "${p}{,/**} rwklm,\n") sharePaths}'';

  policy = name: {
    state = lib.mkDefault config.security.apparmorProfiles.defaultState;
    profile = ''
      include "${cfg.package.apparmor}/samba-${name}"
    '';
  };

  attach = name: lib.mkIf (config.security.apparmor.policies."samba-${name}".state != "disable") {serviceConfig.AppArmorProfile = lib.mkDefault "samba-${name}";};
in {
  config = lib.mkMerge [
    {
      # Stands in for an `apparmor` output on the package: a passthru derivation
      # keeps the package's own output paths, so nothing is rebuilt.
      nixpkgs.overlays = [
        (final: prev: let
          mkProfile = name: extra: ''
            abi <abi/4.0>,
            include <tunables/global>

            profile samba-${name} flags=(attach_disconnected) {
              include <abstractions/base>
              include <abstractions/nameservice>
              include "${final.apparmorRulesFromClosure {
              inherit name baseRules;
            } [prev.samba]}"

              /etc/samba/{,**} r,

              ${prev.samba}/sbin/${name} mr,

              # LimitCORE=infinity makes samba look up the core pattern
              # rpcd_* open the entropy pool read-write
              /dev/urandom w,
              @{PROC}/sys/kernel/core_pattern r,
              @{PROC}/@{pids}/mountinfo r,

              network inet stream,
              network inet6 stream,
              network inet dgram,
              network inet6 dgram,
              network netlink raw,

              /var/lib/samba/{,**} rwkl,
              /var/cache/samba/{,**} rwkl,
              /var/log/samba/{,**} rwk,
              /run/samba/{,**} rwkl,
              /run/lock/samba/{,**} rwkl,
            ${extra}
              include if exists <local/samba-${name}>
            }
          '';
        in {
          samba =
            lib.extendDerivation true {
              apparmor = final.symlinkJoin {
                name = "samba-apparmor";
                paths = [
                  (final.writeTextDir "samba-smbd" (mkProfile "smbd" ''
                    capability net_bind_service,
                    capability setuid,
                    capability setgid,
                    capability chown,
                    capability fowner,
                    capability fsetid,
                    capability dac_override,
                    capability dac_read_search,
                    capability kill,

                    # smbd re-execs its helper daemons
                    ${prev.samba}/sbin/smbd ix,
                    ${prev.samba}/libexec/samba/ r,
                    ${prev.samba}/libexec/samba/* ix,
                    ${prev.samba}/bin/* ix,

                    signal (send, receive) peer=samba-smbd,
                  ''))
                  (final.writeTextDir "samba-nmbd" (mkProfile "nmbd" ''
                    capability net_bind_service,
                  ''))
                  (final.writeTextDir "samba-winbindd" (mkProfile "winbindd" ''
                    capability setuid,
                    capability setgid,
                    capability chown,
                    capability dac_override,
                  ''))
                ];
              };
            }
            prev.samba;
        })
      ];
    }
    (lib.mkIf (cfg.enable && config.security.apparmor.enable) {
      assertions = [
        {
          assertion = cfg.package ? apparmor;
          message = "services.samba.package has no `apparmor` attribute; the samba AppArmor profiles need the package from pkgs.samba.";
        }
      ];

      security.apparmor.policies = {
        samba-smbd = lib.mkIf cfg.smbd.enable (policy "smbd");
        samba-nmbd = lib.mkIf cfg.nmbd.enable (policy "nmbd");
        samba-winbindd = lib.mkIf cfg.winbindd.enable (policy "winbindd");
      };

      security.apparmor.includes = {
        "local/samba-smbd" = lib.mkIf cfg.smbd.enable (mkLocal "smbd" smbdLocal);
        "local/samba-nmbd" = lib.mkIf cfg.nmbd.enable (mkLocal "nmbd" "");
        "local/samba-winbindd" = lib.mkIf cfg.winbindd.enable (mkLocal "winbindd" "");
      };

      # A disabled policy is not loaded, and a missing profile would fail the unit.
      systemd.services = {
        samba-smbd = lib.mkIf cfg.smbd.enable (attach "smbd");
        samba-nmbd = lib.mkIf cfg.nmbd.enable (attach "nmbd");
        samba-winbindd = lib.mkIf cfg.winbindd.enable (attach "winbindd");
      };
    })
  ];
}
