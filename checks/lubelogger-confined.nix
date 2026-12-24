# nixpkgs has no lubelogger test: boot the service with our apparmor and
# hardening modules and the lubelogger profile in enforce mode, serve the web
# UI (which creates the sqlite database in the state directory), then check the
# service carried the profile, nothing was denied across a restart, and a read
# outside the profile is blocked.
{
  flake,
  pkgs,
  ...
}:
pkgs.testers.runNixOSTest {
  name = "lubelogger-confined";
  meta.platforms = ["x86_64-linux"];
  # The profile modules add overlays, which a read-only test nixpkgs rejects.
  node.pkgsReadOnly = false;

  nodes.machine = {lib, ...}: {
    imports = with flake.nixosModules; [apparmor hardening];
    security.apparmorProfiles.defaultState = "enforce";
    # The boot-menu escape hatch is useless in a VM and doubles the build.
    specialisation = lib.mkForce {};
    services.lubelogger.enable = true;
    system.stateVersion = "25.11";
  };

  testScript = ''
    def label():
        pid = machine.succeed("systemctl show -p MainPID --value lubelogger").strip()
        return machine.succeed(f"cat /proc/{pid}/attr/apparmor/current").strip()

    machine.wait_for_unit("lubelogger.service")
    machine.wait_for_open_port(5000)
    assert label() == "lubelogger (enforce)", f"lubelogger label: {label()}"
    page = machine.succeed("curl -sfL http://localhost:5000/")
    assert "LubeLogger" in page, page[:500]
    machine.wait_until_succeeds("find /var/lib/lubelogger -name '*.db' | grep .")

    # A restart reopens the existing database through the profile.
    machine.succeed("systemctl restart lubelogger")
    machine.wait_for_open_port(5000)
    machine.succeed("curl -sfL http://localhost:5000/ | grep LubeLogger")
    assert label() == "lubelogger (enforce)", f"lubelogger label after restart: {label()}"
    machine.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

    # Enforcement actually blocks: root may read /etc/shadow, the profile may not.
    machine.fail("${pkgs.apparmor-bin-utils}/bin/aa-exec -p lubelogger -- ${pkgs.pkgsStatic.busybox}/bin/cat /etc/shadow")
    machine.succeed("journalctl -k --grep 'apparmor=\"DENIED\" operation=\"open\".*profile=\"lubelogger\" name=\"/etc/shadow\"'")
  '';
}
