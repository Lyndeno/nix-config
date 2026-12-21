# Reruns nixpkgs' prowlarr VM test (API writes, then the state directory moved
# to a bind-mounted custom dataDir) with our apparmor and hardening modules
# imported and the prowlarr profile in enforce mode, then checks the service
# carried the profile and nothing was denied, including on the bind-mounted
# dataDir, and a read outside the profile is blocked. The custom-dataDir
# specialisation is kept, so none is dropped here (apparmor adds one that is
# removed instead).
{
  flake,
  pkgs,
  ...
}:
(pkgs.nixosTests.prowlarr.extendNixOS {
  module = {lib, ...}: {
    imports = with flake.nixosModules; [apparmor hardening];
    security.apparmorProfiles.defaultState = "enforce";
    specialisation.no-apparmor = lib.mkForce {};
  };
})
  .extend {
  modules = [
    ({lib, ...}: {
      name = lib.mkForce "prowlarr-confined";
      meta.platforms = lib.mkForce ["x86_64-linux"];
      # The profile modules add overlays, which a read-only test nixpkgs rejects.
      node.pkgsReadOnly = false;
      testScript = lib.mkAfter ''
        def label():
            pid = machine.succeed("systemctl show -p MainPID --value prowlarr").strip()
            return machine.succeed(f"cat /proc/{pid}/attr/apparmor/current").strip()

        # Upstream ends with the bind mount stopped; bring it back.
        machine.succeed("systemctl start var-lib-private-prowlarr.mount prowlarr.service")
        wait_for_prowlarr()
        assert label() == "prowlarr (enforce)", f"prowlarr label: {label()}"
        prowlarr_api("tag", """--json '{"label": "confined"}'""")
        assert "confined" in prowlarr_api("tag")
        prowlarr_api("system/status")
        prowlarr_api("indexer")
        # The writes landed in the bind mount's source.
        machine.succeed("find /srv/prowlarr -name 'prowlarr.db' -newer /etc/os-release | grep .")

        # A restart reopens the database and config through the profile.
        machine.succeed("systemctl restart prowlarr")
        wait_for_prowlarr()
        assert "confined" in prowlarr_api("tag")
        assert label() == "prowlarr (enforce)", f"prowlarr label after restart: {label()}"
        machine.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

        # Enforcement actually blocks: root may read /etc/shadow, the profile may not.
        machine.fail("${pkgs.apparmor-bin-utils}/bin/aa-exec -p prowlarr -- ${pkgs.pkgsStatic.busybox}/bin/cat /etc/shadow")
        machine.succeed("journalctl -k --grep 'apparmor=\"DENIED\" operation=\"open\".*profile=\"prowlarr\" name=\"/etc/shadow\"'")
      '';
    })
  ];
}
