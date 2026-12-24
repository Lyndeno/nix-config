{config, ...}: {
  services.kanidm.provision = {
    # Removing or renaming a person deletes the account and its passkeys.
    persons.lsanche = {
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

    groups = {
      # Accounts and members are added by hand with the kanidm CLI, so provisioning must not reset them.
      family.overwriteMembers = false;
      books_users.members = ["family"];
      plex_users.members = ["family"];
      seerr_users.members = ["family"];
      immich_users.members = ["family"];
    };
  };
}
