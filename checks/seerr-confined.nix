# Reruns nixpkgs' seerr VM test with our apparmor and hardening modules
# imported and the seerr profile in enforce mode, then checks the service
# carried the profile, nothing was denied while it served its API, wrote its
# state and restarted, and a read outside the profile is blocked.
{
  flake,
  pkgs,
  ...
}:
(pkgs.nixosTests.seerr.extendNixOS {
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
      name = lib.mkForce "seerr-confined";
      meta.platforms = lib.mkForce ["x86_64-linux"];
      # The profile modules add overlays, which a read-only test nixpkgs rejects.
      node.pkgsReadOnly = false;
      testScript = lib.mkAfter ''
        def label():
            pid = machine.succeed("systemctl show -p MainPID --value seerr").strip()
            return machine.succeed(f"cat /proc/{pid}/attr/apparmor/current").strip()

        assert label() == "seerr (enforce)", f"seerr label: {label()}"
        status = machine.succeed("curl -sf http://localhost:5055/api/v1/status")
        assert "version" in status, status
        machine.succeed("curl -sf http://localhost:5055/api/v1/settings/public")
        machine.wait_until_succeeds("test -s /var/lib/private/seerr/settings.json")
        machine.succeed("find /var/lib/private/seerr -name '*.sqlite3' | grep .")

        # A restart reopens the existing database and settings.
        machine.succeed("systemctl restart seerr")
        machine.wait_for_open_port(5055)
        machine.succeed("curl -sf http://localhost:5055/api/v1/status")
        assert label() == "seerr (enforce)", f"seerr label after restart: {label()}"
        machine.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

        # Enforcement actually blocks: root may read /etc/shadow, the profile may not.
        machine.fail("${pkgs.apparmor-bin-utils}/bin/aa-exec -p seerr -- ${pkgs.pkgsStatic.busybox}/bin/cat /etc/shadow")
        machine.succeed("journalctl -k --grep 'apparmor=\"DENIED\" operation=\"open\".*profile=\"seerr\" name=\"/etc/shadow\"'")
      '';
    })
  ];
}
