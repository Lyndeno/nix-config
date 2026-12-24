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
in {
  imports = [
    ./apps.nix
    ./gate.nix
  ];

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

      provision.enable = true;
    };

    # Kanidm only speaks TLS, so override localProxy's http:// upstream.
    localProxy.subDomains.idm.extraConfig.proxyPass = "https://${bind}";

    # The live SQLite file would be a torn copy; the online backups are what gets kept.
    hostBackup.extraExcludes = ["/var/lib/kanidm/kanidm.db*"];
  };

  # Read the wildcard cert, and restart when it renews.
  users.users.kanidm.extraGroups = [config.security.acme.certs.${domain}.group];
  security.acme.certs.${domain}.reloadServices = ["kanidm.service"];
}
