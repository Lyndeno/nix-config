# services.sso.apps: each service module declares its app, and this creates the Kanidm client, groups and secret.
{
  config,
  lib,
  ...
}: let
  inherit (lib) mkOption types;
  inherit (config.networking) domain;
  origin = config.services.kanidm.server.settings.origin;
  inherit (config.services.sso) apps;

  toUrl = name: target:
    if lib.hasPrefix "/" target
    then "https://${name}.${domain}${target}"
    else target;

  mkClient = name: app: let
    # A client nothing logs in through only adds a tile to Kanidm's app page.
    login = app.callbacks != [];
    urls = map (toUrl name) (
      if login
      then app.callbacks
      else ["/"]
    );
  in {
    inherit (app) displayName;
    imageFile = app.icon;
    originUrl =
      if lib.length urls == 1
      then lib.head urls
      else urls;
    originLanding = toUrl name app.landing;
    basicSecretFile = lib.mkIf app.manageSecret config.age.secrets."kanidm-${name}".path;
    preferShortUsername = login && app.shortUsername;
    scopeMaps = lib.genAttrs app.groups (_: ["openid"] ++ lib.optionals login ["profile" "email"]);
    claimMaps = lib.mkIf (app.adminRole != null) {
      ${app.adminRole.claim} = {
        inherit (app.adminRole) joinType;
        valuesByGroup."${name}_admins" = [app.adminRole.value];
      };
    };
  };
in {
  options.services.sso.apps = mkOption {
    description = "Apps on Kanidm's app page, keyed by subdomain.";
    default = {};
    type = types.attrsOf (types.submodule ({
      name,
      config,
      ...
    }: {
      options = {
        displayName = mkOption {
          type = types.str;
          description = "Name on the tile.";
        };
        icon = mkOption {
          type = types.path;
          description = "Tile icon. Kanidm fails to start if it does not exist.";
        };
        landing = mkOption {
          type = types.str;
          default = "/";
          description = "Where the tile leads, as a path on the app or a full URL.";
        };
        tile = mkOption {
          type = types.bool;
          default = true;
          description = "Whether to create a Kanidm client, and with it a tile.";
        };
        callbacks = mkOption {
          type = types.listOf types.str;
          default = [];
          description = "OAuth2 redirect targets, as paths on the app or full URLs. Leave empty if the app has no OIDC login.";
        };
        groups = mkOption {
          type = types.listOf types.str;
          default = ["${name}_users"];
          description = "Groups that see the tile and, if there is an OIDC login, may use it.";
        };
        shortUsername = mkOption {
          type = types.bool;
          default = true;
          description = "Whether the OIDC username is `name` rather than `name@idm...`.";
        };
        adminRole = mkOption {
          default = null;
          description = "Claim sent for members of `<name>_admins`.";
          type = types.nullOr (types.submodule {
            options = {
              claim = mkOption {
                type = types.str;
                description = "Claim name.";
              };
              value = mkOption {
                type = types.str;
                default = "admin";
                description = "Claim value.";
              };
              joinType = mkOption {
                type = types.str;
                default = "array";
                description = "How Kanidm encodes the value.";
              };
            };
          });
        };
        manageSecret = mkOption {
          type = types.bool;
          default = config.callbacks != [];
          defaultText = lib.literalExpression "callbacks != []";
          description = "Whether the client secret comes from `kanidm_<name>.age`, readable by the group `<name>`. Otherwise Kanidm generates it.";
        };
        endpoints = mkOption {
          type = types.attrsOf types.str;
          readOnly = true;
          description = "Kanidm URLs for the app's own OIDC settings.";
          default = rec {
            issuer = "${origin}/oauth2/openid/${name}";
            discovery = "${issuer}/.well-known/openid-configuration";
            userinfo = "${issuer}/userinfo";
            jwks = "${issuer}/public_key.jwk";
            authorize = "${origin}/ui/oauth2";
            token = "${origin}/oauth2/token";
          };
        };
      };
    }));
  };

  config = {
    services.kanidm.provision = {
      groups = lib.genAttrs (lib.concatLists (lib.mapAttrsToList (name: app:
        app.groups ++ lib.optional (app.adminRole != null) "${name}_admins")
      apps)) (_: {});
      systems.oauth2 = lib.mapAttrs mkClient (lib.filterAttrs (_: app: app.tile) apps);
    };

    age.secrets = lib.mapAttrs' (name: _:
      lib.nameValuePair "kanidm-${name}" {
        file = ../../../secrets/${config.networking.hostName}/kanidm_${name}.age;
        owner = "kanidm";
        group = name;
        mode = "0440";
      }) (lib.filterAttrs (_: app: app.manageSecret) apps);
  };
}
