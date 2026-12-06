# Draft for nixos/modules/services/printing/cupsd.nix. Filters, backends and
# drivers run as children of cupsd and inherit the profile (ix): they are about
# fifty programs from several packages that all read job data from the spool and
# write to it or to the device, so one profile with the union of their access is
# the realistic boundary. The attachment path is the resolved binary: sbin is a
# symlink to bin.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.printing;
  exe = "${cfg.package}/bin/cupsd";
  # What the module links into cupsd's ServerBin tree.
  progs = [cfg.package pkgs.libcupsfilters pkgs.cups-filters pkgs.ghostscript] ++ cfg.drivers;
  # Wrapper scripts in the filter packages run under bash and read fonts through a fontconfig store path.
  shells = [pkgs.bashInteractive pkgs.gnugrep];
in {
  config = lib.mkIf (cfg.enable && config.security.apparmor.enable) {
    security.apparmor.policies.cupsd = {
      state = lib.mkDefault config.security.apparmorProfiles.defaultState;
      profile = ''
        abi <abi/4.0>,
        include <tunables/global>

        profile cupsd ${exe} flags=(attach_disconnected) {
          include <abstractions/base>
          include <abstractions/nameservice>
          include "${pkgs.apparmorRulesFromClosure {
            name = "cupsd";
            # Default rules minus libexec ix: helpers are listed by hand below.
            baseRules = [
              "$path r"
              "$path/etc/** r"
              "$path/share/** mr"
              "$path/lib/**.so* mr"
              "$path/lib64/**.so* mr"
              "$path/lib/** r"
              "$path/lib64/** r"
            ];
          }
          (progs ++ shells)}"

          ${exe} mr,

          # Filters, backends and drivers inherit this profile
          ${lib.concatMapStringsSep "\n          " (p: "${p}/{bin,lib/cups,libexec/cups}/** mrix,") progs}

          # cups-exec drops each filter to the lp user
          capability setuid,
          capability setgid,
          capability chown,
          capability kill,
          capability dac_override,
          capability fowner,
          capability net_bind_service,

          # /etc/cups -> /var/lib/cups -> generated config in the store
          /etc/cups/ r,
          /nix/store/*-cupsd.conf/etc/cups/cupsd.conf r,
          /nix/store/*-cups-files.conf/etc/cups/cups-files.conf r,
          /nix/store/*-client.conf/etc/cups/client.conf r,
          /nix/store/*-snmp.conf/etc/cups/snmp.conf r,
          ${pkgs.bashInteractive}/bin/bash mrix,
          ${pkgs.gnugrep}/bin/grep mrix,
          # fontconfig and fonts the filter wrappers point at
          /nix/store/*-fontconfig-conf/{,**} r,
          /nix/store/*-fc-*.conf r,
          /nix/store/*-fc-cache/* r,
          # falls back to ~/.cache or /tmp/.cache
          deny /var/cache/fontconfig/ w,
          /nix/store/*-dejavu-fonts-minimal-*/{,**} r,
          # wrappers probe for a controlling terminal
          deny /dev/tty rw,

          # ServerBin and DataDir: a buildEnv of symlinks into the filter packages
          /nix/store/*-cups-progs/{,**} r,
          /var/lib/cups/{,**} rwk,
          /var/cache/cups/{,**} rwk,
          /var/spool/cups/{,**} rwk,
          /run/cups/{,**} rwk,
          # Ghostscript and the image filters work in temporary files
          /tmp/{,**} rwkl,

          # usb backend: device enumeration through sysfs, udev data and libusb
          /dev/bus/usb/{,**} rw,
          /sys/bus/{,usb/,usb/devices/} r,
          /sys/class/ r,
          /sys/devices/**/{uevent,busnum,devnum,speed,descriptors,idVendor,idProduct,bConfigurationValue} r,
          /run/udev/data/* r,

          network unix stream,
          network inet stream,
          network inet6 stream,
          network inet dgram,
          network inet6 dgram,
          network netlink raw,

          include if exists <local/cupsd>
        }
      '';
    };
  };
}
