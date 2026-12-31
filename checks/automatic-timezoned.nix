# End-to-end test for automatic-timezoned, which nixpkgs has none of: GeoClue's
# static source reports a fixed location in Edmonton, and the daemon must set
# the system timezone to match. It runs with our apparmor (enforce) and
# hardening modules, then checks both daemons carried their profiles, nothing
# was denied, and the daemon's profile blocks a read outside it.
{
  flake,
  pkgs,
  ...
}:
pkgs.testers.runNixOSTest {
  name = "automatic-timezoned";
  meta.platforms = ["x86_64-linux"];
  # The module adds an overlay, which a read-only test nixpkgs rejects.
  node.pkgsReadOnly = false;

  nodes.machine = {lib, ...}: {
    imports = with flake.nixosModules; [apparmor hardening];

    security.apparmorProfiles.defaultState = "enforce";
    # The boot-menu escape hatch is useless in a VM and doubles the build.
    specialisation = lib.mkForce {};

    services.automatic-timezoned.enable = true;
    # The module ships a polkit rule for set-timezone but doesn't enable polkit;
    # without it timedated refuses SetTimezone (upstream bug, hidden on desktops).
    security.polkit.enable = true;

    # Only the static source, so the location needs no network.
    location = {
      latitude = 53.5461;
      longitude = -113.4938;
    };
    services.geoclue2 = {
      enableStatic = true;
      staticAltitude = 0;
      staticAccuracy = 1000;
      enableWifi = false;
      enable3G = false;
      enableCDMA = false;
      enableModemGPS = false;
      enableNmea = false;
    };

    system.stateVersion = "25.11";
  };

  testScript = ''
    def label(unit):
        return machine.succeed(
            f"cat /proc/$(systemctl show -p MainPID --value {unit})/attr/apparmor/current"
        ).strip()

    machine.wait_for_unit("automatic-timezoned.service")
    machine.wait_until_succeeds(
        "timedatectl show -p Timezone --value | grep -x America/Edmonton", timeout=60
    )
    machine.succeed("journalctl -u automatic-timezoned --grep 'Set timezone to \"America/Edmonton\"'")

    for unit, profile in [("automatic-timezoned", "automatic-timezoned"), ("geoclue", "geoclue")]:
        got = label(unit)
        assert got == f"{profile} (enforce)", f"{unit} label: {got}"
    machine.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

    # Enforcement actually blocks: root may read /etc/shadow, the profile may not.
    # Static cat, because the profile only maps glibc and libgcc.
    machine.fail("${pkgs.apparmor-bin-utils}/bin/aa-exec -p automatic-timezoned -- ${pkgs.pkgsStatic.busybox}/bin/cat /etc/shadow")
    machine.succeed("journalctl -k --grep 'apparmor=\"DENIED\" operation=\"open\".*profile=\"automatic-timezoned\" name=\"/etc/shadow\"'")
  '';
}
