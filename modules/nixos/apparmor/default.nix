# meta.description = "AppArmor with per-service profiles (complain by default) and a no-apparmor boot entry"
#
# Each file in ./profiles is written as a draft nixpkgs module hunk: it only
# references the service's own cfg, pkgs and apparmorRulesFromClosure, plus
# security.apparmorProfiles.defaultState for its state (dropped upstream, where
# policies default to "enforce"). Hosts change all profiles via defaultState, or
# one with `security.apparmor.policies.<name>.state = "enforce";`.
{
  config,
  pkgs,
  lib,
  ...
}: {
  imports = [
    ./profiles/automatic-timezoned.nix
    ./profiles/geoclue.nix
    ./profiles/acme-dns.nix
    ./profiles/avahi-daemon.nix
    ./profiles/cupsd.nix
    ./profiles/cups-browsed.nix
    ./profiles/iwd.nix
    ./profiles/lubelogger.nix
    ./profiles/prowlarr.nix
    ./profiles/samba.nix
    ./profiles/seerr.nix
    ./profiles/syncthing.nix
    ./profiles/tailscaled.nix
    ./profiles/tika.nix
    ./profiles/transmission.nix
    ./profiles/vikunja.nix
  ];

  options.security.apparmorProfiles.defaultState = lib.mkOption {
    type = lib.types.enum ["disable" "complain" "enforce"];
    default = "complain";
    description = "State of the local profiles in ./profiles unless a policy overrides it.";
  };

  config = {
    security.apparmor.enable = true;

    environment.systemPackages = with pkgs; [
      apparmor-bin-utils
      apparmor-utils
    ];

    # Upstream gap: p11-kit's trust module (GnuTLS) reads the CA store from
    # /etc/ssl/trust-source, which nixpkgs' ssl_certs abstraction omits.
    security.apparmor.includes."abstractions/ssl_certs" = lib.mkAfter ''
      ${config.environment.etc."ssl/trust-source".source}/ r,
      ${config.environment.etc."ssl/trust-source".source}/** r,
    '';

    # Boot-menu escape hatch if a profile or the LSM itself breaks boot.
    specialisation.no-apparmor.configuration.security.apparmor.enable = lib.mkForce false;
  };
}
