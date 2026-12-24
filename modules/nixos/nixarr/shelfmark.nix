# Shelfmark runs in the VPN namespace, so it needs a narrow way back to Prowlarr on the host.
{
  config,
  pkgs,
  ...
}: let
  inherit (config.networking) domain;
  inherit (config.nixarr) mediaDir shelfmark transmission;
  inherit (config.vpnNamespaces.wg) bridgeAddress namespaceAddress;
in {
  nixarr.shelfmark = {
    enable = true;
    # It asks sites for Brotli but lacks the decoder, so those pages come out as garbage.
    package = pkgs.shelfmark.overrideAttrs (old: {
      pythonPath = old.pythonPath ++ [pkgs.python314Packages.brotli];
    });
    # The default is already taken by the monitoring stack.
    port = 8086;
    vpn = {
      enable = true;
      # localProxy reaches the namespace directly.
      configureNginx = false;
    };
  };

  # Everything else in the namespace still leaves through the VPN only.
  vpnNamespaces.wg.allowedEgress = [bridgeAddress];
  networking.firewall.interfaces.wg-br.allowedTCPPorts = [443];

  systemd.services.shelfmark.serviceConfig.BindReadOnlyPaths = [
    "${pkgs.writeText "shelfmark-hosts" ''
      127.0.0.1 localhost
      ${bridgeAddress} prowlarr.${domain}
    ''}:/etc/hosts"
  ];

  services = {
    shelfmark.environment = {
      # The gate handles logins.
      AUTH_METHOD = "none";
      ONBOARDING = "false";
      # Its own resolvers would ignore the hosts file above.
      CUSTOM_DNS = "system";
      USE_DOH = "false";

      INGEST_DIR = "${mediaDir}/library/books";
      DESTINATION_AUDIOBOOK = "${mediaDir}/library/audiobooks";
      OPENLIBRARY_ENABLED = "true";
      PROWLARR_ENABLED = "true";
      PROWLARR_URL = "https://prowlarr.${domain}";
      PROWLARR_TORRENT_CLIENT = "transmission";
      TRANSMISSION_URL = "http://${namespaceAddress}:${toString transmission.uiPort}";
    };

    localProxy.subDomains.shelfmark.extraConfig = {
      proxyPass = "http://${namespaceAddress}:${toString shelfmark.port}";
      proxyWebsockets = true;
    };

    # Lets the namespace past the gate; Prowlarr's API still asks for its key.
    nginx.virtualHosts."prowlarr.${domain}".locations."/".extraConfig = ''
      satisfy any;
      allow ${namespaceAddress};
      deny all;
    '';
  };
}
