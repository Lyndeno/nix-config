# Reruns nixpkgs' geoclue2 VM test (static source, demo agent, where-am-i as a
# user) with our apparmor and hardening modules imported and the geoclue
# profile in enforce mode, then checks the daemon carried the profile and
# nothing was denied, then that a read outside the profile is blocked.
{
  flake,
  pkgs,
  ...
}:
(pkgs.nixosTests.geoclue2.extendNixOS {
  module = {lib, ...}: {
    imports = with flake.nixosModules; [apparmor hardening];
    security.apparmorProfiles.defaultState = "enforce";
    # The boot-menu escape hatch is useless in a VM and doubles the build.
    specialisation = lib.mkForce {};
  };
})
  .extend {
  modules = [
    ({lib, ...}: {
      name = lib.mkForce "geoclue-confined";
      meta.platforms = lib.mkForce ["x86_64-linux"];
      # The module adds an overlay, which a read-only test nixpkgs rejects.
      node.pkgsReadOnly = false;
      testScript = lib.mkAfter ''
        label = machine.succeed(
            "cat /proc/$(systemctl show -p MainPID --value geoclue)/attr/apparmor/current"
        ).strip()
        assert label == "geoclue (enforce)", f"geoclue label: {label}"
        machine.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

        # Enforcement actually blocks: root may read /etc/shadow, the profile may not.
        # (aa-exec can't probe exec rules: the transition is checked by the caller.)
        machine.fail("${pkgs.apparmor-bin-utils}/bin/aa-exec -p geoclue -- ${pkgs.coreutils}/bin/cat /etc/shadow")
        machine.succeed("journalctl -k --grep 'apparmor=\"DENIED\" operation=\"open\".*profile=\"geoclue\" name=\"/etc/shadow\"'")
      '';
    })
  ];
}
