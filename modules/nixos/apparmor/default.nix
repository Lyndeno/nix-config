# meta.description = "AppArmor with per-service profiles (complain by default) and a no-apparmor boot entry"
#
# Each file in ./profiles is written as a draft nixpkgs module hunk: it only
# references the service's own cfg, pkgs and apparmorRulesFromClosure, so it
# can be moved upstream unchanged. Hosts promote one with
# `security.apparmor.policies.<name>.state = "enforce";`.
{
  pkgs,
  lib,
  ...
}: {
  imports = [./profiles/automatic-timezoned.nix];

  security.apparmor.enable = true;

  environment.systemPackages = with pkgs; [
    apparmor-bin-utils
    apparmor-utils
  ];

  # Boot-menu escape hatch if a profile or the LSM itself breaks boot.
  specialisation.no-apparmor.configuration.security.apparmor.enable = lib.mkForce false;
}
