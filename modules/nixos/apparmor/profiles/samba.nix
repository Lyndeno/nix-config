# Draft for nixos/modules/services/network-filesystems/samba.nix. Profiles are
# applied with the units' AppArmorProfile= (smbd's children, forked and setuid()ed
# to the client or the share's "force user", stay confined). Share paths come from
# services.samba.settings; shares not given there ([homes], usershares) need rules
# in <local/samba-smbd>.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.samba;

  sharePaths = lib.unique (lib.concatMap (s: lib.optional (lib.isAttrs s && s ? path) (toString s.path)) (lib.attrValues (removeAttrs cfg.settings ["global"])));

  rulesFromClosure = name:
    pkgs.apparmorRulesFromClosure {
      inherit name;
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
    } ([cfg.package] ++ config.system.nssModules.list);

  mkProfile = name: extra: ''
    abi <abi/4.0>,
    include <tunables/global>

    profile samba-${name} flags=(attach_disconnected) {
      include <abstractions/base>
      include <abstractions/nameservice>
      include "${rulesFromClosure name}"

      ${config.environment.etc."samba/smb.conf".source} r,
      /etc/samba/{,**} r,

      ${cfg.package}/sbin/${name} mr,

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

  smbd = ''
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
      ${cfg.package}/sbin/smbd ix,
      ${cfg.package}/libexec/samba/ r,
      ${cfg.package}/libexec/samba/* ix,
      ${cfg.package}/bin/* ix,

      signal (send, receive) peer=samba-smbd,

      # Shares, read and written as the connected user
    ${lib.concatMapStrings (p: "  ${p}{,/**} rwklm,\n") sharePaths}'';

  nmbd = ''
    capability net_bind_service,
  '';

  winbindd = ''
    capability setuid,
    capability setgid,
    capability chown,
    capability dac_override,
  '';
in {
  config = lib.mkIf (cfg.enable && config.security.apparmor.enable) {
    security.apparmor.policies = let
      state = lib.mkDefault config.security.apparmorProfiles.defaultState;
    in {
      samba-smbd = lib.mkIf cfg.smbd.enable {
        inherit state;
        profile = mkProfile "smbd" smbd;
      };
      samba-nmbd = lib.mkIf cfg.nmbd.enable {
        inherit state;
        profile = mkProfile "nmbd" nmbd;
      };
      samba-winbindd = lib.mkIf cfg.winbindd.enable {
        inherit state;
        profile = mkProfile "winbindd" winbindd;
      };
    };

    # A disabled policy is not loaded, and a missing profile would fail the unit.
    systemd.services = let
      attach = name: lib.mkIf (config.security.apparmor.policies."samba-${name}".state != "disable") {serviceConfig.AppArmorProfile = lib.mkDefault "samba-${name}";};
    in {
      samba-smbd = lib.mkIf cfg.smbd.enable (attach "smbd");
      samba-nmbd = lib.mkIf cfg.nmbd.enable (attach "nmbd");
      samba-winbindd = lib.mkIf cfg.winbindd.enable (attach "winbindd");
    };
  };
}
