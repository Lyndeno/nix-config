# Reruns nixpkgs' prowlarr VM test (API writes, then the state directory moved
# to a bind-mounted custom dataDir) with our hardening module imported, then
# checks the sandbox applies and the API still serves and persists after the
# move. The custom-dataDir specialisation is kept, so no specialisation is
# dropped here (the hardening module adds none).
{
  flake,
  pkgs,
  ...
}:
(pkgs.nixosTests.prowlarr.extendNixOS {
  module = {imports = [flake.nixosModules.hardening];};
})
  .extend {
  modules = [
    ({lib, ...}: {
      name = lib.mkForce "prowlarr-hardened";
      meta.platforms = lib.mkForce ["x86_64-linux"];
      testScript = lib.mkAfter ''
        props = dict(
            l.split("=", 1)
            for l in machine.succeed(
                "systemctl show -p ProtectSystem -p NoNewPrivileges -p MemoryDenyWriteExecute"
                " -p RestrictAddressFamilies -p PrivateDevices prowlarr"
            ).splitlines()
        )
        assert props["NoNewPrivileges"] == "yes", props
        assert props["ProtectSystem"] == "strict", props
        assert props["MemoryDenyWriteExecute"] == "no", props
        assert "AF_NETLINK" not in props["RestrictAddressFamilies"], props
        # Upstream ends with the bind mount stopped; bring it back.
        machine.succeed("systemctl start var-lib-private-prowlarr.mount prowlarr.service")
        wait_for_prowlarr()
        prowlarr_api("tag", """--json '{"label": "after-hardening"}'""")
        assert "after-hardening" in prowlarr_api("tag")
      '';
    })
  ];
}
