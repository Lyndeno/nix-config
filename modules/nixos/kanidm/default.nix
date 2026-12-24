# meta.description = "Kanidm identity provider (OIDC/passkeys) for local services"
{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (config.networking) domain;
  idm = "idm.${domain}";
  bind = "127.0.0.1:8443";
  certDir = config.security.acme.certs.${domain}.directory;

  # oauth2-proxy puts Kanidm logins in front of these, as they have no SSO of their own.
  sso = "sso.${domain}";
  ssoPort = 4180;
  gatedApps = ["sonarr" "radarr" "prowlarr" "transmission" "books"];
  gatedSettings = {
    # Turns off the app's own login, so it must never listen beyond localhost.
    auth.method = "External";
    server.bindaddress = "localhost";
  };

  # A client nothing logs in through: it only adds a tile to Kanidm's app page.
  tileOnly = name: displayName: group: imageFile: {
    inherit displayName imageFile;
    originUrl = "https://${name}.${domain}/";
    originLanding = "https://${name}.${domain}/";
    scopeMaps.${group} = ["openid"];
  };

  # Read by both ends of each OAuth2 client.
  clientSecret = name: {
    file = ../../../secrets/${config.networking.hostName}/kanidm_${name}.age;
    owner = "kanidm";
    group = name;
    mode = "0440";
  };
in {
  age.secrets = {
    kanidm-grafana = clientSecret "grafana";
    kanidm-hydra = clientSecret "hydra";
    kanidm-paperless = clientSecret "paperless";
    kanidm-oauth2-proxy = clientSecret "oauth2-proxy";
    kanidm-lubelogger = clientSecret "lubelogger";
    # OpenIDConfig__ClientSecret, holding the same client secret as above.
    lubelogger-oidc.file = ../../../secrets/${config.networking.hostName}/lubelogger_oidc.age;
    oauth2-proxy-cookie.file = ../../../secrets/${config.networking.hostName}/oauth2-proxy_cookie.age;
    # Login for Transmission's phone app, which cannot go through Kanidm.
    transmission-htpasswd = {
      file = ../../../secrets/${config.networking.hostName}/transmission_htpasswd.age;
      owner = config.services.nginx.user;
    };
    # PAPERLESS_SOCIALACCOUNT_PROVIDERS, which embeds the same client secret as above.
    paperless-oidc = {
      file = ../../../secrets/${config.networking.hostName}/paperless_oidc.age;
      owner = "paperless";
    };
  };

  # The VPN namespace forwards this port from other devices straight to Transmission, skipping nginx.
  # Drop it in the raw table, which runs before that forwarding.
  networking.firewall = let
    rule = "PREROUTING ! -i lo -p tcp --dport ${toString config.nixarr.transmission.uiPort} -j DROP";
  in {
    extraCommands = ''
      ip46tables -t raw -D ${rule} 2>/dev/null || true
      ip46tables -t raw -I ${rule}
    '';
    extraStopCommands = ''
      ip46tables -t raw -D ${rule} 2>/dev/null || true
    '';
  };

  services = {
    kanidm = {
      # Upgrade one minor version at a time.
      package = pkgs.kanidmWithSecretProvisioning_1_12;

      server = {
        enable = true;
        settings = {
          # Not the apex: passkeys and cookies are bound to this, and changing it breaks them.
          domain = idm;
          origin = "https://${idm}";
          bindaddress = bind;
          tls_chain = "${certDir}/fullchain.pem";
          tls_key = "${certDir}/key.pem";
          online_backup.versions = 7;
        };
      };

      client = {
        enable = true;
        settings.uri = "https://${idm}";
      };

      provision = {
        enable = true;
        # Removing or renaming a person deletes the account and its passkeys.
        persons.lsanche = {
          displayName = "Lyndon Sanche";
          mailAddresses = ["lsanche@${domain}"];
          groups = [
            "grafana_users"
            "grafana_admins"
            "hydra_users"
            "hydra_admins"
            "paperless_users"
            "paperless_admins"
            "immich_users"
            "immich_admins"
            "media_admins"
            "seerr_users"
            "plex_users"
            "lubelogger_users"
          ];
        };
        groups = {
          grafana_users = {};
          grafana_admins = {};
          hydra_users = {};
          hydra_admins = {};
          paperless_users = {};
          paperless_admins = {};
          immich_users = {};
          immich_admins = {};
          media_admins = {};
          seerr_users = {};
          plex_users = {};
          lubelogger_users = {};
        };
        systems.oauth2 = {
          grafana = {
            displayName = "Grafana";
            imageFile = "${config.services.grafana.package}/share/grafana/public/img/grafana_icon.svg";
            originUrl = "https://grafana.${domain}/login/generic_oauth";
            originLanding = "https://grafana.${domain}/login/generic_oauth";
            basicSecretFile = config.age.secrets.kanidm-grafana.path;
            preferShortUsername = true;
            scopeMaps.grafana_users = ["openid" "profile" "email"];
            claimMaps.grafana_role.valuesByGroup.grafana_admins = ["GrafanaAdmin"];
          };
          hydra = {
            displayName = "Hydra";
            imageFile = "${pkgs.nixos-icons}/share/icons/hicolor/scalable/apps/nix-snowflake.svg";
            originUrl = "https://hydra.${domain}/oidc-callback/kanidm";
            originLanding = "https://hydra.${domain}/oidc-redirect/kanidm";
            basicSecretFile = config.age.secrets.kanidm-hydra.path;
            scopeMaps.hydra_users = ["openid" "profile" "email"];
            claimMaps.hydra_roles.valuesByGroup.hydra_admins = ["admin"];
          };
          paperless = {
            displayName = "Paperless";
            imageFile = "${config.services.paperless.package}/lib/paperless-ngx/static/frontend/en-US/icon-512.png";
            originUrl = "https://paperless.${domain}/accounts/oidc/kanidm/login/callback/";
            originLanding = "https://paperless.${domain}/accounts/oidc/kanidm/login/";
            basicSecretFile = config.age.secrets.kanidm-paperless.path;
            preferShortUsername = true;
            scopeMaps.paperless_users = ["openid" "profile" "email"];
            claimMaps.paperless_roles.valuesByGroup.paperless_admins = ["admin"];
          };
          # The Immich side is set in its admin page: any services.immich.settings makes that page read-only.
          # Kanidm generates the secret; read it with `kanidm system oauth2 show-basic-secret immich`.
          immich = {
            displayName = "Immich";
            imageFile = "${config.services.immich.package}/lib/node_modules/immich/build/www/icon.svg";
            originUrl = [
              "https://immich.${domain}/auth/login"
              "https://immich.${domain}/user-settings"
              "app.immich:///oauth-callback"
            ];
            originLanding = "https://immich.${domain}/auth/login?autoLaunch=1";
            preferShortUsername = true;
            scopeMaps.immich_users = ["openid" "profile" "email"];
            claimMaps.immich_role = {
              # Immich compares against a plain string, not an array.
              joinType = "ssv";
              valuesByGroup.immich_admins = ["admin"];
            };
          };
          lubelogger = {
            displayName = "LubeLogger";
            imageFile = "${config.services.lubelogger.package}/lib/lubelogger/wwwroot/defaults/lubelogger_icon_192.png";
            originUrl = "https://lubelogger.${domain}/Login/RemoteAuth";
            originLanding = "https://lubelogger.${domain}/";
            basicSecretFile = config.age.secrets.kanidm-lubelogger.path;
            preferShortUsername = true;
            scopeMaps.lubelogger_users = ["openid" "profile" "email"];
          };
          # Logs in to every gated app, but Kanidm cannot hide its tile, so it doubles as Sonarr's.
          oauth2-proxy = {
            displayName = "Sonarr";
            imageFile = "${config.services.sonarr.package}/lib/sonarr/bin/UI/Content/Images/logo.svg";
            originUrl = "https://${sso}/oauth2/callback";
            originLanding = "https://sonarr.${domain}/";
            basicSecretFile = config.age.secrets.kanidm-oauth2-proxy.path;
            preferShortUsername = true;
            # The only access check: Kanidm refuses anyone outside this group.
            scopeMaps.media_admins = ["openid" "profile" "email"];
          };
          radarr = tileOnly "radarr" "Radarr" "media_admins" "${config.services.radarr.package}/lib/radarr/UI/Content/Images/logo.svg";
          prowlarr = tileOnly "prowlarr" "Prowlarr" "media_admins" "${config.services.prowlarr.package}/lib/prowlarr/UI/Content/Images/logo.svg";
          transmission =
            tileOnly "transmission" "Transmission" "media_admins" "${config.services.transmission.package}/share/transmission/public_html/images/favicon.svg"
            // {originLanding = "https://transmission.${domain}/transmission/web/";};
          books = tileOnly "books" "Calibre-Web" "media_admins" "${config.services.calibre-web.package}/${pkgs.python3.sitePackages}/calibreweb/cps/static/icon.svg";
          # Seerr keeps its own Plex login, so this group only controls who sees the tile.
          seerr = tileOnly "seerr" "Seerr" "seerr_users" "${config.nixarr.seerr.package}/share/public/os_icon.svg";
          # Same for Plex, whose root address answers browsers with a 401.
          plex =
            tileOnly "plex" "Plex" "plex_users" "${pkgs.plexRaw}/lib/plexmediaserver/Resources/Graphics/dlna-icon-260.png"
            // {originLanding = "https://plex.${domain}/web/";};
        };
      };
    };

    # Kanidm only speaks TLS, so override localProxy's http:// upstream.
    localProxy.subDomains = {
      idm.extraConfig.proxyPass = "https://${bind}";
      sso.port = ssoPort;
    };

    grafana.settings."auth.generic_oauth" = {
      enabled = true;
      name = "Kanidm";
      client_id = "grafana";
      client_secret = "$__file{${config.age.secrets.kanidm-grafana.path}}";
      use_pkce = true;
      scopes = "openid profile email";
      auth_url = "https://${idm}/ui/oauth2";
      token_url = "https://${idm}/oauth2/token";
      api_url = "https://${idm}/oauth2/openid/grafana/userinfo";
      login_attribute_path = "preferred_username";
      allow_assign_grafana_admin = true;
      role_attribute_path = "contains(grafana_role[*], 'GrafanaAdmin') && 'GrafanaAdmin' || 'Viewer'";
    };

    hydra.extraConfig = ''
      <oidc>
        <provider kanidm>
          display_name = "Kanidm"
          discovery_url = "https://${idm}/oauth2/openid/hydra/.well-known/openid-configuration"
          client_id = "hydra"
          client_secret_file = "${config.age.secrets.kanidm-hydra.path}"
        </provider>
      </oidc>
    '';

    paperless = {
      environmentFile = config.age.secrets.paperless-oidc.path;
      settings = {
        PAPERLESS_APPS = "allauth.socialaccount.providers.openid_connect";
        # /accounts/login/?loggedout=1 still shows the password form.
        PAPERLESS_REDIRECT_LOGIN_TO_SSO = true;
        PAPERLESS_SOCIAL_ACCOUNT_SYNC_GROUPS_CLAIM = "paperless_roles";
        # Checked on every SSO login: leaving paperless_admins revokes superuser.
        PAPERLESS_SOCIAL_ACCOUNT_SYNC_SUPERUSER_GROUP = "admin";
      };
    };

    # Logins themselves are switched on in LubeLogger's settings page, which also sets the fallback password.
    lubelogger = {
      environmentFile = config.age.secrets.lubelogger-oidc.path;
      settings = {
        # An SSO login with this email becomes the root user, which owns the existing data.
        EnableRootUserOIDC = "true";
        DefaultReminderEmail = "lsanche@${domain}";
        OpenIDConfig__Name = "Kanidm";
        OpenIDConfig__ClientId = "lubelogger";
        OpenIDConfig__AuthURL = "https://${idm}/ui/oauth2";
        OpenIDConfig__TokenURL = "https://${idm}/oauth2/token";
        OpenIDConfig__UserInfoURL = "https://${idm}/oauth2/openid/lubelogger/userinfo";
        OpenIDConfig__JwksURL = "https://${idm}/oauth2/openid/lubelogger/public_key.jwk";
        OpenIDConfig__RedirectURL = "https://lubelogger.${domain}/Login/RemoteAuth";
        OpenIDConfig__UsePKCE = "true";
        OpenIDConfig__ValidateState = "true";
      };
    };

    oauth2-proxy = {
      enable = true;
      provider = "oidc";
      clientID = "oauth2-proxy";
      clientSecretFile = config.age.secrets.kanidm-oauth2-proxy.path;
      oidcIssuerUrl = "https://${idm}/oauth2/openid/oauth2-proxy";
      redirectURL = "https://${sso}/oauth2/callback";
      scope = "openid profile email";
      httpAddress = "http://127.0.0.1:${toString ssoPort}";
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
        whitelist-domain = ".${domain}";
        # Keeps the tokens out of the cookie, which could otherwise outgrow nginx's header buffer.
        session-cookie-minimal = true;
      };
      nginx = {
        domain = sso;
        virtualHosts = lib.genAttrs (map (app: "${app}.${domain}") gatedApps) (_: {});
      };
    };
    sonarr.settings = gatedSettings;
    radarr.settings = gatedSettings;
    prowlarr.settings = gatedSettings;

    # Signs in the existing account whose name matches the Kanidm username.
    calibre-web.options.reverseProxyAuth = {
      enable = true;
      header = "X-Remote-User";
    };

    nginx.virtualHosts = {
      "books.${domain}".locations = {
        "/".extraConfig = ''
          auth_request_set $preferred_username $upstream_http_x_auth_request_preferred_username;
          proxy_set_header X-Remote-User $preferred_username;
        '';
        # E-readers cannot go through Kanidm, so these keep Calibre-Web's own sync token and password.
        # The header must be cleared here, or a client could send it to sign in as anyone.
        "~ ^/(kobo|opds)(/|$)" = {
          proxyPass = "http://localhost:${toString config.services.calibre-web.listen.port}";
          extraConfig = ''
            auth_request off;
            proxy_set_header X-Remote-User "";
          '';
        };
      };
      # The web UI and phone apps share this path, so take either a gate session or the app's password.
      "transmission.${domain}".locations."= /transmission/rpc" = {
        proxyPass = "http://localhost:${toString config.nixarr.transmission.uiPort}";
        extraConfig = ''
          satisfy any;
          auth_basic "Transmission";
          auth_basic_user_file ${config.age.secrets.transmission-htpasswd.path};
          proxy_set_header Authorization "";
          # Replaces the inherited 401 redirect to Kanidm, which an app cannot follow.
          error_page 418 = @redirectToAuth2ProxyLogin;
        '';
      };
      # nixarr's host-side proxy to the namespaced Transmission listens on 0.0.0.0, which would skip the gate.
      "127.0.0.1:${toString config.nixarr.transmission.uiPort}".listen = lib.mkForce [
        {
          addr = "127.0.0.1";
          port = config.nixarr.transmission.uiPort;
        }
      ];
    };

    # The live SQLite file would be a torn copy; the online backups are what gets kept.
    hostBackup.extraExcludes = ["/var/lib/kanidm/kanidm.db*"];
  };

  # OIDC discovery runs at startup and needs Kanidm to answer through nginx.
  systemd.services.oauth2-proxy = {
    wants = ["kanidm.service" "nginx.service"];
    after = ["kanidm.service" "nginx.service"];
    startLimitIntervalSec = 0;
    serviceConfig.RestartSec = 5;
  };

  # Read the wildcard cert, and restart when it renews.
  users.users.kanidm.extraGroups = [config.security.acme.certs.${domain}.group];
  security.acme.certs.${domain}.reloadServices = ["kanidm.service"];
}
