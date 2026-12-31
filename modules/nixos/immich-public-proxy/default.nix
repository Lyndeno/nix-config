# meta.description = "Public proxy for Immich share links, backed by Immich over Tailscale"
{config, ...}: let
  domain = "photos.lyndeno.ca";
in {
  services = {
    immich-public-proxy = {
      enable = true;
      immichUrl = "https://immich.lyndeno.ca";
      publicBaseUrl = "https://${domain}";
      settings.ipp = {
        showHomePage = false;
        downloadOriginalPhoto = true;
        allowDownloadAll = 1;
      };
    };
    nginx = {
      enable = true;
      recommendedProxySettings = true;
      recommendedTlsSettings = true;
      virtualHosts.${domain} = {
        enableACME = true;
        forceSSL = true;
        locations."/".proxyPass = "http://127.0.0.1:${toString config.services.immich-public-proxy.port}";
      };
    };
  };
  networking.firewall.allowedTCPPorts = [80 443];
}
