# Kanidm

Single sign-on at `idm.<domain>`. Apps and groups are declared in Nix. People can be declared too
(see `hosts/morpheus/sso.nix`), or added by hand as below.

## Adding a user by hand

Run these on the Kanidm host.

1. Get a password for `idm_admin` and log in with it. It changes every time Kanidm starts.

   ```bash
   cd / # sudo cannot run as another user from inside your home directory
   sudo -u kanidm kanidmd recover-account -c "$(systemctl cat kanidm | grep -oE '/nix/store/[^ ]*server.toml' | head -1)" idm_admin
   kanidm login -D idm_admin
   ```

2. Create the account and add it to `family`.

   ```bash
   kanidm person create NAME "Display Name" -D idm_admin
   kanidm person update NAME --mail EMAIL -D idm_admin
   kanidm group add-members family NAME -D idm_admin
   ```

   To link to accounts they already have, `NAME` must match their Calibre-Web username and `EMAIL`
   their Immich email.

3. Create a setup link, valid here for 24 hours, and send it to them privately. Anyone who has it can
   take over the account.

   ```bash
   kanidm person credential create-reset-token NAME --ttl 86400 -D idm_admin
   ```

   They add a passkey and must click **Save Changes**, or it is not kept.

## Removing access

```bash
kanidm group remove-members family NAME -D idm_admin # keep the account
kanidm person delete NAME -D idm_admin               # delete it, with its passkeys
```

Sessions already open in the gated apps can last up to 7 days.

## Good to know

- Only add people by hand to `family`, or to another group with `overwriteMembers = false`. Every other
  group is reset to its Nix members when Kanidm starts.
- `sso.nix` decides which apps `family` opens.
- Hand-added accounts exist only in Kanidm's database. Its nightly backups are in
  `/var/lib/kanidm/backups`.
- Gated apps keep their own session. To switch users in one browser, also sign out at
  `https://sso.<domain>/oauth2/sign_out`.
