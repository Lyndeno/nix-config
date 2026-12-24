# meta.description = "Calibre-Web ebook library server"
{
  config,
  pkgs,
  ...
}: {
  services = {
    calibre-web = {
      enable = true;
      listen.port = 8083;
      options = {
        enableBookUploading = true;
        enableBookConversion = true;
        enableKepubify = true;
        # Signs in the existing account whose name matches the Kanidm username.
        reverseProxyAuth = {
          enable = true;
          header = config.services.sso.apps.books.gate.userHeader;
        };
      };
    };

    sso.apps.books = {
      displayName = "Calibre-Web";
      icon = "${config.services.calibre-web.package}/${pkgs.python3.sitePackages}/calibreweb/cps/static/icon.svg";
      groups = ["media_admins"];
      gate = {
        enable = true;
        userHeader = "X-Remote-User";
        # E-readers cannot go through Kanidm, so these keep Calibre-Web's own sync token and password.
        bypass = ["kobo" "opds"];
      };
    };

    localProxy.subDomains.books = {
      inherit (config.services.calibre-web.listen) port;
    };
  };
}
