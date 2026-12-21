# Reruns nixpkgs' transmission_4 VM node (daemon with the upstream AppArmor
# profile) with our apparmor module imported and the profile in enforce mode.
# Upstream only waits for the unit; this drives the daemon: an RPC call, a
# torrent verified from the download dir (read) with its resume data saved
# (write), then checks the label, no denials, and that the profile blocks a
# read outside it.
{
  flake,
  pkgs,
  ...
}:
# The profile is named after the daemon it attaches to.
let
  profile = "${pkgs.transmission_4}/bin/transmission-daemon";
in
  (pkgs.nixosTests.transmission_4.extendNixOS {
    module = {lib, ...}: {
      imports = with flake.nixosModules; [apparmor];
      security.apparmorProfiles.defaultState = "enforce";
      # The boot-menu escape hatch is useless in a VM and doubles the build.
      specialisation = lib.mkForce {};
    };
  })
  .extend {
    modules = [
      ({lib, ...}: {
        name = lib.mkForce "transmission-confined";
        meta.platforms = lib.mkForce ["x86_64-linux"];
        # The profile modules add overlays, which a read-only test nixpkgs rejects.
        node.pkgsReadOnly = false;
        # Upstream's script ends in machine.shutdown(), so replace rather than append.
        testScript = lib.mkForce ''
          start_all()
          machine.wait_for_unit("transmission")
          machine.wait_for_open_port(9091)

          label = machine.succeed(
              "cat /proc/$(systemctl show -p MainPID --value transmission)/attr/apparmor/current"
          ).strip()
          assert label == "${profile} (enforce)", f"transmission label: {label}"

          # RPC round trip (the session-id handshake is done by transmission-remote).
          machine.succeed("transmission-remote -l")

          # Seed a torrent from data already in the download dir: reads the data,
          # writes the torrent copy and resume file under the settings dir.
          machine.succeed("""
            d=/var/lib/transmission/Downloads
            head -c 1048576 /dev/urandom > $d/payload.bin
            chown transmission: $d/payload.bin
            ${pkgs.transmission_4}/bin/transmission-create -o $d/payload.torrent $d/payload.bin
            chown transmission: $d/payload.torrent
          """)
          machine.succeed("transmission-remote -a /var/lib/transmission/Downloads/payload.torrent -w /var/lib/transmission/Downloads")
          machine.wait_until_succeeds("transmission-remote -l | grep -E '(Seeding|Idle).*payload.bin'")
          machine.wait_until_succeeds("ls /var/lib/transmission/.config/transmission-daemon/resume/*.resume")
          machine.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

          # Enforcement actually blocks: root may read /etc/shadow, the profile may not.
          # (aa-exec can't probe exec rules: the transition is checked by the caller.)
          machine.fail("${pkgs.apparmor-bin-utils}/bin/aa-exec -p ${profile} -- ${pkgs.pkgsStatic.busybox}/bin/cat /etc/shadow")
          machine.succeed("journalctl -k --grep 'apparmor=\"DENIED\" operation=\"open\".*profile=\"${profile}\" name=\"/etc/shadow\"'")
        '';
      })
    ];
  }
