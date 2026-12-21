# meta.description = "Plex Media Server"
{
  services = {
    plex = {
      enable = true;
      openFirewall = true;
      group = "media";
    };
    localProxy.subDomains.plex = {
      port = 32400;
      extraConfig = {
        proxyWebsockets = true;
        extraConfig = "proxy_buffering off;";
      };
    };
  };
}
