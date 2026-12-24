# services.sso.apps.<name>.gate: oauth2-proxy puts a Kanidm login in front of apps with no OIDC of their own.
{
  config,
  lib,
  ...
}: let
  inherit (lib) mkOption types;
  inherit (config.networking) domain;
  sso = "sso.${domain}";
  port = 4180;
  claim = "gated_apps";
  gated = lib.filterAttrs (_: app: app.gate.enable) config.services.sso.apps;
  groups = lib.unique (lib.concatMap (app: app.groups) (lib.attrValues gated));
in {
  options.services.sso.apps = mkOption {
    type = types.attrsOf (types.submodule {
      options.gate = {
        enable = lib.mkEnableOption "a Kanidm login in front of the app's localProxy subdomain";
        userHeader = mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "Header that passes the Kanidm username to the app.";
        };
        bypass = mkOption {
          type = types.listOf types.str;
          default = [];
          description = "Top-level paths left outside the gate, which the app must protect itself.";
        };
      };
    });
  };

  config = {
    age.secrets.oauth2-proxy-cookie.file = ../../../secrets/${config.networking.hostName}/oauth2-proxy_cookie.age;

    services = {
      sso.apps.oauth2-proxy = {
        # Kanidm cannot hide the tile of a client that does logins.
        displayName = "App gate";
        icon = "${config.services.kanidm.package}/ui/hpkg/img/logo-square.svg";
        landing = "${config.services.kanidm.server.settings.origin}/ui/apps";
        callbacks = ["https://${sso}/oauth2/callback"];
        inherit groups;
      };

      # Lists the gated apps each person may open; nginx has oauth2-proxy check it for every site.
      kanidm.provision.systems.oauth2.oauth2-proxy.claimMaps.${claim}.valuesByGroup =
        lib.genAttrs groups (group: lib.attrNames (lib.filterAttrs (_: app: lib.elem group app.groups) gated));

      localProxy.subDomains.sso.port = port;

      oauth2-proxy = {
        enable = true;
        provider = "oidc";
        clientID = "oauth2-proxy";
        clientSecretFile = config.age.secrets.kanidm-oauth2-proxy.path;
        oidcIssuerUrl = config.services.sso.apps.oauth2-proxy.endpoints.issuer;
        redirectURL = "https://${sso}/oauth2/callback";
        scope = "openid profile email";
        httpAddress = "http://127.0.0.1:${toString port}";
        reverseProxy = true;
        trustedProxyIP = ["127.0.0.1"];
        setXauthrequest = true;
        email.domains = ["*"];
        cookie = {
          domain = ".${domain}";
          secretFile = config.age.secrets.oauth2-proxy-cookie.path;
        };
        extraConfig = {
          code-challenge-method = "S256";
          skip-provider-button = true;
          oidc-groups-claim = claim;
          whitelist-domain = ".${domain}";
          # Keeps the tokens out of the cookie, which could otherwise outgrow nginx's header buffer.
          session-cookie-minimal = true;
        };
        nginx = {
          domain = sso;
          virtualHosts = lib.mapAttrs' (name: _: lib.nameValuePair "${name}.${domain}" {allowed_groups = [name];}) gated;
        };
      };

      nginx.virtualHosts = lib.mapAttrs' (name: {gate, ...}: let
        host = "${name}.${domain}";
      in
        lib.nameValuePair host {
          locations = lib.mkMerge [
            (lib.mkIf (gate.userHeader != null) {
              "/".extraConfig = ''
                auth_request_set $preferred_username $upstream_http_x_auth_request_preferred_username;
                proxy_set_header ${gate.userHeader} $preferred_username;
              '';
            })
            (lib.mkIf (gate.bypass != []) {
              "~ ^/(${lib.concatStringsSep "|" gate.bypass})(/|$)" = {
                inherit (config.services.nginx.virtualHosts.${host}.locations."/") proxyPass;
                # The header must be cleared here, or a client could send it to sign in as anyone.
                extraConfig =
                  ''
                    auth_request off;
                  ''
                  + lib.optionalString (gate.userHeader != null) ''
                    proxy_set_header ${gate.userHeader} "";
                  '';
              };
            })
          ];
        })
      gated;
    };

    # OIDC discovery runs at startup and needs Kanidm to answer through nginx.
    systemd.services.oauth2-proxy = {
      wants = ["kanidm.service" "nginx.service"];
      after = ["kanidm.service" "nginx.service"];
      startLimitIntervalSec = 0;
      serviceConfig.RestartSec = 5;
    };
  };
}
