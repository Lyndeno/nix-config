# Draft for nixos/modules/services/search/tika.nix. The unit runs a bash wrapper
# that execs the JVM, so the profile has no attachment path and is applied with
# the unit's AppArmorProfile=. tika-server re-execs the JVM as a child process
# and spawns tesseract for OCR; both stay inside this profile.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.tika;
  package = cfg.package.override {
    inherit (cfg) enableOcr;
    enableGui = false;
  };
in {
  config = lib.mkIf (cfg.enable && config.security.apparmor.enable) {
    security.apparmor.policies.tika = {
      state = lib.mkDefault config.security.apparmorProfiles.defaultState;
      profile = ''
        abi <abi/4.0>,
        include <tunables/global>

        profile tika flags=(attach_disconnected) {
          include <abstractions/base>
          include <abstractions/nameservice>
          include "${pkgs.apparmorRulesFromClosure {
          name = "tika";
          # Default rules, with ix on the closure's bin: the wrapper, the JVM, the
          # PATH java wrapper the child is started through, tesseract and the JVM's
          # process launcher; the JVM's conf and the tesseract language data are read.
          baseRules = [
            "$path r"
            "$path/bin/* mrix"
            "$path/lib/jspawnhelper ix"
            "$path/etc/** r"
            "$path/conf/** r"
            "$path/*.traineddata r"
            "$path/share/** mr"
            "$path/lib/**.so* mr"
            "$path/lib64/**.so* mr"
            "$path/lib/** r"
            "$path/lib64/** r"
          ];
        } [package]}"

          network inet stream,
          network inet6 stream,

          # StateDirectory and CacheDirectory (DynamicUser keeps them under private/)
          owner /var/lib/private/tika/{,**} rwk,
          owner /var/cache/private/tika/{,**} rwk,
          # PrivateTmp: the JVM's hsperfdata and the parser's temp files
          owner /tmp/{,**} rwk,

          # JVM runtime probes: cgroup limits, process stats
          / r,
          @{PROC}/@{pids}/{cgroup,mountinfo,stat} r,
          @{PROC}/@{pid}/coredump_filter rw,
          @{PROC}/@{pids}/ r,
          @{PROC}/@{pid}/fd/ r,
          /sys/fs/cgroup/cgroup.controllers r,
          /sys/fs/cgroup/**/memory.max r,
          # The JVM probes for a controlling terminal
          deny /dev/tty rw,
          ${lib.optionalString (cfg.configFile != null) "${cfg.configFile} r,"}
          include if exists <local/tika>
        }
      '';
    };

    # A disabled policy is not loaded, and a missing profile would fail the unit.
    systemd.services.tika.serviceConfig.AppArmorProfile = lib.mkIf (config.security.apparmor.policies.tika.state != "disable") (lib.mkDefault "tika");
  };
}
