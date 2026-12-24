# Reruns nixpkgs' hydra VM test (queue runner build, notify mail, web API,
# ad-hoc builds) with our hardening module imported, then checks the web UI
# carries the sandbox, kept serving through the whole run and logged no
# sandbox refusals, and that build logs are still served.
{
  flake,
  pkgs,
  ...
}:
(pkgs.nixosTests.hydra.extendNixOS {
  module = {lib, ...}: {
    imports = [flake.nixosModules.hardening];
    specialisation = lib.mkForce {};
  };
})
.extend {
  modules = [
    ({lib, ...}: {
      name = lib.mkForce "hydra-hardened";
      meta.platforms = lib.mkForce ["x86_64-linux"];
      testScript = lib.mkAfter ''
        props = dict(
            l.split("=", 1)
            for l in machine.succeed(
                "systemctl show -p ProtectSystem -p PrivateUsers -p NoNewPrivileges -p MemoryDenyWriteExecute -p CapabilityBoundingSet -p ActiveState -p NRestarts hydra-server"
            ).splitlines()
        )
        machine.log(f"hydra-server: {props}")
        assert props["ProtectSystem"] == "strict", props
        assert props["PrivateUsers"] == "yes", props
        assert props["NoNewPrivileges"] == "yes", props
        assert props["MemoryDenyWriteExecute"] == "no", props
        assert props["CapabilityBoundingSet"] == "", props
        assert props["ActiveState"] == "active", props
        assert props["NRestarts"] == "0", props
        # Still serving after the whole build/notify cycle, as a confined user.
        machine.succeed("curl -sf http://localhost:3000/ -o /dev/null")
        machine.succeed("curl -sf http://localhost:3000/jobset/adhoc/adhoc -H 'Accept: application/json' | jq -e .name")
        machine.succeed("curl -sf http://localhost:3000/build/1 -H 'Accept: application/json' | jq -e .buildstatus")
        # Logs and GC roots sit under paths the unit may write.
        rw = machine.succeed("systemctl show -p ReadWritePaths --value hydra-server")
        for p in ("/var/lib/hydra/build-logs", "/nix/var/nix/gcroots/hydra"):
            assert p in rw, (p, rw)
        machine.succeed("curl -sf http://localhost:3000/build/1/nixlog/1/raw -o /dev/null")
        machine.fail("journalctl -u hydra-server -o cat | grep -iE 'permission denied|read-only file system|operation not permitted'")
      '';
    })
  ];
}
