# nixpkgs has no lubelogger test: boot the service with our hardening module,
# check the sandbox applies, the web UI is served and its sqlite database is
# created in the state directory under ProtectSystem=strict.
{
  flake,
  pkgs,
  ...
}:
pkgs.testers.nixosTest {
  name = "lubelogger-hardened";
  meta.platforms = ["x86_64-linux"];

  nodes.machine = {lib, ...}: {
    imports = [flake.nixosModules.hardening];
    specialisation = lib.mkForce {};
    services.lubelogger.enable = true;
    system.stateVersion = "25.11";
  };

  testScript = ''
    machine.wait_for_unit("lubelogger.service")
    machine.wait_for_open_port(5000)

    props = dict(
        l.split("=", 1)
        for l in machine.succeed(
            "systemctl show -p ProtectSystem -p NoNewPrivileges -p MemoryDenyWriteExecute"
            " -p RestrictAddressFamilies -p SystemCallFilter lubelogger"
        ).splitlines()
    )
    assert props["NoNewPrivileges"] == "yes", props
    assert props["ProtectSystem"] == "strict", props
    assert props["MemoryDenyWriteExecute"] == "no", props
    assert " mount " not in props["SystemCallFilter"], props

    page = machine.succeed("curl -sfL http://localhost:5000/")
    assert "LubeLogger" in page, page[:500]
    machine.wait_until_succeeds("find /var/lib/lubelogger -name '*.db' | grep .")
    machine.succeed("systemctl is-active lubelogger")
  '';
}
