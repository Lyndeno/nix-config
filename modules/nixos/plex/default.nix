# meta.description = "Plex Media Server"
{pkgs, ...}: {
  services = {
    plex = {
      enable = true;
      openFirewall = true;
      group = "media";
    };
    # Plex keeps its own login. Its root address answers browsers with a 401.
    sso.apps.plex = {
      displayName = "Plex";
      icon = "${pkgs.plexRaw}/lib/plexmediaserver/Resources/Graphics/dlna-icon-260.png";
      landing = "/web/";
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
