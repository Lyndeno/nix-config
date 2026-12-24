# meta.description = "LubeLogger vehicle maintenance tracker"
{config, ...}: let
  inherit (config.networking) domain;
  inherit (config.services.sso.apps.lubelogger) endpoints;
in {
  # OpenIDConfig__ClientSecret, holding the same client secret as kanidm_lubelogger.age.
  age.secrets.lubelogger-oidc.file = ../../../secrets/${config.networking.hostName}/lubelogger_oidc.age;

  services = {
    # Logins themselves are switched on in LubeLogger's settings page, which also sets the fallback password.
    lubelogger = {
      enable = true;
      environmentFile = config.age.secrets.lubelogger-oidc.path;
      settings = {
        # An SSO login with this email becomes the root user, which owns the existing data.
        EnableRootUserOIDC = "true";
        DefaultReminderEmail = "lsanche@${domain}";
        OpenIDConfig__Name = "Kanidm";
        OpenIDConfig__ClientId = "lubelogger";
        OpenIDConfig__AuthURL = endpoints.authorize;
        OpenIDConfig__TokenURL = endpoints.token;
        OpenIDConfig__UserInfoURL = endpoints.userinfo;
        OpenIDConfig__JwksURL = endpoints.jwks;
        OpenIDConfig__RedirectURL = "https://lubelogger.${domain}/Login/RemoteAuth";
        OpenIDConfig__UsePKCE = "true";
        OpenIDConfig__ValidateState = "true";
      };
    };

    localProxy.subDomains.lubelogger = {};

    sso.apps.lubelogger = {
      displayName = "LubeLogger";
      icon = "${config.services.lubelogger.package}/lib/lubelogger/wwwroot/defaults/lubelogger_icon_192.png";
      callbacks = ["/Login/RemoteAuth"];
    };
  };
}
