# Reruns samba-hardened (guest forced-user share, password share, nmbd lookup,
# winbindd ping) with the apparmor module imported and the profiles in the state
# given by defaultState, then checks the labels and that the profile blocks a
# read outside it.
{
  flake,
  pkgs,
  ...
}:
((import ./samba-hardened.nix {inherit flake pkgs;}).extendNixOS {
  module = {lib, ...}: {
    imports = with flake.nixosModules; [apparmor];
    security.apparmorProfiles.defaultState = "enforce";
    specialisation = lib.mkForce {};
  };
})
.extend {
  modules = [
    ({lib, ...}: {
      name = lib.mkOverride 40 "samba-confined";
      # The module adds an overlay, which a read-only test nixpkgs rejects.
      node.pkgsReadOnly = false;
      testScript = lib.mkOrder 2000 ''
        for d in ("smbd", "nmbd", "winbindd"):
            label = server.succeed(f"cat /proc/$(systemctl show -p MainPID --value samba-{d})/attr/apparmor/current").strip()
            assert label == f"samba-{d} (enforce)", label
        server.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

        # Enforcement blocks: root may read /etc/shadow, the profile may not.
        server.fail("${pkgs.apparmor-bin-utils}/bin/aa-exec -p samba-smbd -- ${pkgs.pkgsStatic.busybox}/bin/cat /etc/shadow")
        server.succeed("journalctl -k --grep 'apparmor=\"DENIED\" operation=\"open\".*profile=\"samba-smbd\" name=\"/etc/shadow\"'")
      '';
    })
  ];
}
