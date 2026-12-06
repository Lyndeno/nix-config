# smbd, nmbd and winbindd run as root and parse SMB/NetBIOS from the LAN.
# smbd forks one child per connection that setuid()s to the client (or the
# share's "force user"), so it keeps a real capability set and no PrivateUsers;
# ProtectProc/ProcSubset stay default for the same reason (root without
# CAP_SYS_PTRACE must still see its children). nixpkgs sets no sandboxing on
# these units. Shares that cannot be bounded from the settings ([homes], %
# macros, usershares) fall back to ProtectSystem=full.
{commonHardening}: {
  config,
  lib,
  ...
}: let
  cfg = config.services.samba;

  sharePaths = lib.concatMap (s: lib.optional (lib.isAttrs s && s ? path) (toString s.path)) (lib.attrValues (removeAttrs cfg.settings ["global"]));
  unbounded = cfg.usershares.enable || cfg.settings ? homes || lib.any (lib.hasInfix "%") sharePaths;
  underHome = lib.any (p: lib.any (h: lib.hasPrefix h p) ["/home" "/root" "/run/user"]) sharePaths;

  base =
    commonHardening
    // {
      # Lock, cache, state, log and pid directories (smbd -b). /var/lock and
      # /var/run are symlinks into /run.
      ReadWritePaths =
        ["/var/lib/samba" "/var/cache/samba" "/var/log/samba" "/var/lock/samba" "/var/run/samba"]
        ++ map (p: "-${p}") sharePaths;
      # The pid file lives in /run/samba, which a strict /run would not let samba create.
      RuntimeDirectory = "samba";
      RuntimeDirectoryPreserve = "yes";
      ProtectSystem =
        if unbounded
        then "full"
        else "strict";
      ProtectHome = !(unbounded || underHome);
      RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6" "AF_NETLINK"];
      # Files are created with the share's create/directory mask, not ours.
      UMask = "0022";
    };
in {
  config = lib.mkIf cfg.enable {
    systemd.services = {
      samba-smbd.serviceConfig = lib.mapAttrs (_: lib.mkDefault) (base
        // {
          # Children switch to the client's uid/gid and must read and write
          # files as anyone; CAP_SYS_ADMIN (security.NTACL with acl_xattr) is
          # deliberately left out.
          CapabilityBoundingSet = ["CAP_NET_BIND_SERVICE" "CAP_SETUID" "CAP_SETGID" "CAP_CHOWN" "CAP_FOWNER" "CAP_FSETID" "CAP_DAC_OVERRIDE" "CAP_DAC_READ_SEARCH" "CAP_KILL"];
        });
      # Only binds 137/138 and answers name queries.
      samba-nmbd.serviceConfig = lib.mapAttrs (_: lib.mkDefault) (base
        // {
          CapabilityBoundingSet = ["CAP_NET_BIND_SERVICE"];
          SystemCallFilter = commonHardening.SystemCallFilter ++ ["~@privileged"];
        });
      samba-winbindd.serviceConfig = lib.mapAttrs (_: lib.mkDefault) (base
        // {
          CapabilityBoundingSet = ["CAP_SETUID" "CAP_SETGID" "CAP_CHOWN" "CAP_DAC_OVERRIDE"];
        });
    };
  };
}
