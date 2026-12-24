# meta.description = "Calibre-Web ebook library server"
{
  config,
  pkgs,
  ...
}: {
  services = {
    calibre-web = {
      enable = true;
      # Calibre only embeds the library cover when it also exports it, so drop the flag that skips it.
      package = pkgs.calibre-web.overrideAttrs (old: {
        postPatch =
          (old.postPatch or "")
          + ''
            substituteInPlace $(find . -name embed_helper.py) \
              --replace-fail " '--dont-save-cover'," ""
          '';
      });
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
