# meta.description = "Serves the latest niri screenshot from Hydra publicly, for the README"
{pkgs, ...}: let
  domain = "screenshot.lyndeno.ca";
  stateDir = "readme-screenshot";
  source = "https://hydra.lyndeno.ca/job/nix-config/master/x86_64-linux.pkgs-niri-screenshot/latest/download-by-type/file/png";
in {
  # Copied rather than proxied: Hydra redirects to its tailnet-only address, and
  # the last picture stays up when it is unreachable.
  systemd.services.readme-screenshot = {
    description = "Fetch the latest niri screenshot from Hydra";
    wants = ["network-online.target"];
    after = ["network-online.target"];
    startAt = "*:0/15";
    path = [pkgs.curl];
    script = ''
      curl --fail --silent --show-error --location --max-time 120 \
        --output "$STATE_DIRECTORY/niri.png.new" ${source}
      mv "$STATE_DIRECTORY/niri.png.new" "$STATE_DIRECTORY/niri.png"
    '';
    serviceConfig = {
      Type = "oneshot";
      User = "nginx";
      Group = "nginx";
      StateDirectory = stateDir;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      NoNewPrivileges = true;
    };
  };

  services.nginx = {
    enable = true;
    recommendedTlsSettings = true;
    virtualHosts.${domain} = {
      enableACME = true;
      forceSSL = true;
      locations = {
        "/".return = "404";
        # GitHub's image proxy caches for a long time unless told not to.
        "= /niri.png" = {
          root = "/var/lib/${stateDir}";
          extraConfig = ''add_header Cache-Control "no-cache";'';
        };
      };
    };
  };
  networking.firewall.allowedTCPPorts = [80 443];
}
