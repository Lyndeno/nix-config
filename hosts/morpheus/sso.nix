{config, ...}: {
  # Removing or renaming a person deletes the account and its passkeys.
  services.kanidm.provision.persons.lsanche = {
    displayName = "Lyndon Sanche";
    mailAddresses = ["lsanche@${config.networking.domain}"];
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
      "books_users"
      "seerr_users"
      "plex_users"
      "lubelogger_users"
    ];
  };
}
