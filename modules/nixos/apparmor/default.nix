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
  # Every *.nix in ./profiles is imported, so a new profile is just a new file.
  imports = let
    dir = ./profiles;
    files = lib.filterAttrs (n: t: t == "regular" && lib.hasSuffix ".nix" n) (builtins.readDir dir);
  in
    map (n: dir + "/${n}") (builtins.attrNames files);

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
