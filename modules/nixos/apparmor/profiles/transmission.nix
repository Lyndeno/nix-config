# Draft for nixos/modules/services/torrent/transmission.nix. nixpkgs already
# ships this profile; only its state follows our defaultState here (upstream it
# is "enforce"). Drop this file when upstreaming.
{
  config,
  lib,
  ...
}: {
  config = lib.mkIf (config.services.transmission.enable && config.security.apparmor.enable) {
    security.apparmor.policies."bin.transmission-daemon".state = lib.mkDefault config.security.apparmorProfiles.defaultState;
  };
}
