# meta.description = "Kanidm identity provider (OIDC/passkeys) for local services"
{
  config,
  pkgs,
  ...
}: let
  inherit (config.networking) domain;
  idm = "idm.${domain}";
  bind = "127.0.0.1:8443";
  certDir = config.security.acme.certs.${domain}.directory;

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
    # PAPERLESS_SOCIALACCOUNT_PROVIDERS, which embeds the same client secret as above.
    paperless-oidc = {
      file = ../../../secrets/${config.networking.hostName}/paperless_oidc.age;
      owner = "paperless";
    };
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
            imageFile = "${config.services.immich.package}/lib/node_modules/immich/build/www/manifest-icon-512.maskable.png";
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
        };
      };
    };

    # Kanidm only speaks TLS, so override localProxy's http:// upstream.
    localProxy.subDomains.idm.extraConfig.proxyPass = "https://${bind}";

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

    # The live SQLite file would be a torn copy; the online backups are what gets kept.
    hostBackup.extraExcludes = ["/var/lib/kanidm/kanidm.db*"];
  };

  # Read the wildcard cert, and restart when it renews.
  users.users.kanidm.extraGroups = [config.security.acme.certs.${domain}.group];
  security.acme.certs.${domain}.reloadServices = ["kanidm.service"];
}
