# Reruns nixpkgs' seerr VM test with our hardening module imported, then checks
# the sandbox applies and the API reports its status and persists its settings
# in the state directory under it.
{
  flake,
  pkgs,
  ...
}:
(pkgs.nixosTests.seerr.extendNixOS {
  module = {lib, ...}: {
    imports = [flake.nixosModules.hardening];
    specialisation = lib.mkForce {};
  };
})
  .extend {
  modules = [
    ({lib, ...}: {
      name = lib.mkForce "seerr-hardened";
      meta.platforms = lib.mkForce ["x86_64-linux"];
      testScript = lib.mkAfter ''
        props = dict(
            l.split("=", 1)
            for l in machine.succeed(
                "systemctl show -p ProtectSystem -p NoNewPrivileges -p MemoryDenyWriteExecute"
                " -p RestrictAddressFamilies -p CapabilityBoundingSet -p SystemCallFilter seerr"
            ).splitlines()
        )
        assert props["NoNewPrivileges"] == "yes", props
        assert props["MemoryDenyWriteExecute"] == "no", props
        assert "AF_NETLINK" not in props["RestrictAddressFamilies"], props
        assert props["CapabilityBoundingSet"] == "", props
        assert " mount " not in props["SystemCallFilter"] and " ptrace " not in props["SystemCallFilter"], props

        status = machine.succeed("curl -sf http://localhost:5055/api/v1/status")
        assert "version" in status, status
        # The state dir is written (sqlite DB, settings.json) through the sandbox.
        machine.wait_until_succeeds("test -s /var/lib/seerr/settings.json || test -s /var/lib/private/seerr/settings.json || test -s /var/lib/private/seerr/config/settings.json")
        machine.succeed("systemctl is-active seerr")
      '';
    })
  ];
}
