# Reruns nixpkgs' syncthing-folders scenario (three nodes syncing plain,
# encrypted and filtered folders over unix-socket and TCP GUIs) with the
# syncthing profile applied, then checks the label, that nothing was denied
# and that a read outside the profile is blocked. nixpkgs' test runs in
# containers, which need the uid-range builder feature, so its nodes are
# reused here as VMs.
{
  flake,
  pkgs,
  ...
}:
pkgs.testers.runNixOSTest ({lib, ...}: let
  upstream = import "${pkgs.path}/nixos/tests/syncthing/folders.nix" {inherit lib pkgs;};
  state = "enforce";
in {
  name = "syncthing-confined";
  meta.platforms = ["x86_64-linux"];
  # The module adds an overlay, which a read-only test nixpkgs rejects.
  node.pkgsReadOnly = false;
  nodes = upstream.containers;
  defaults = {
    imports = with flake.nixosModules; [apparmor hardening];
    security.apparmorProfiles.defaultState = state;
    # The boot-menu escape hatch is useless in a VM and doubles the build.
    specialisation = lib.mkForce {};
  };
  testScript = ''
    ${upstream.testScript}

    for m in (a, b, c):
        pid = m.succeed("systemctl show -p MainPID --value syncthing").strip()
        label = m.succeed(f"cat /proc/{pid}/attr/apparmor/current").strip()
        assert label == "syncthing (${state})", f"{m.name} label: {label}"
        m.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

    # Enforcement actually blocks: root may read /etc/shadow, the profile may not.
    # (aa-exec can't probe exec rules: the transition is checked by the caller.)
    a.fail("${pkgs.apparmor-bin-utils}/bin/aa-exec -p syncthing -- ${pkgs.pkgsStatic.busybox}/bin/cat /etc/shadow")
    a.succeed("journalctl -k --grep 'apparmor=\"DENIED\" operation=\"open\".*profile=\"syncthing\" name=\"/etc/shadow\"'")
  '';
})
