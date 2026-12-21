# Reruns nixpkgs' printing-service scenario (a server sharing a printer and a
# client with remote queues, printing PDF, PS, PNG and text through cupsd's
# filters) with our hardening module imported on both nodes, then checks the
# sandbox settings really apply. The apparmor module runs cupsd (and the
# filters it forks) under its profile in enforce mode: no denials, and a read
# outside it fails. The USB backend and real printers are not
# exercised: the shared queue points at a fake usb:// device.
{
  flake,
  pkgs,
  ...
}:
(pkgs.nixosTests.printing-service.extendNixOS {
  module = {lib, ...}: {
    imports = with flake.nixosModules; [apparmor hardening];
    security.apparmorProfiles.defaultState = "enforce";
    specialisation = lib.mkForce {};
  };
})
.extend {
  modules = [
    ({lib, ...}: {
      name = lib.mkForce "cups-hardened";
      meta.platforms = lib.mkForce ["x86_64-linux"];
      # The module adds an overlay, which a read-only test nixpkgs rejects.
      node.pkgsReadOnly = false;
      testScript = lib.mkAfter ''
        for m in (server, client):
            m.succeed("systemctl is-active cups.service")
            props = dict(
                l.split("=", 1)
                for l in m.succeed(
                    "systemctl show -p NoNewPrivileges -p ProtectSystem -p PrivateDevices -p PrivateUsers"
                    " -p MemoryDenyWriteExecute -p RestrictAddressFamilies -p CapabilityBoundingSet"
                    " -p ProtectKernelModules cups.service"
                ).splitlines()
            )
            assert props["NoNewPrivileges"] == "yes", props
            assert props["ProtectSystem"] == "full", props
            assert props["PrivateDevices"] == "no", props
            assert props["MemoryDenyWriteExecute"] == "no", props
            assert props["ProtectKernelModules"] == "yes", props
            assert "AF_INET" in props["RestrictAddressFamilies"], props
            assert "cap_setuid" in props["CapabilityBoundingSet"], props
            assert "cap_sys_admin" not in props["CapabilityBoundingSet"], props
            # An unprivileged user can still reach the socket.
            m.succeed("setpriv --reuid=nobody --regid=nogroup --clear-groups lpstat -r")
            m.fail("journalctl -u cups.service -b | grep -iE 'operation not permitted|permission denied|seccomp'")

        # The scheduler and its filters ran confined and nothing was denied.
        for m in (server, client):
            label = m.succeed(
                "cat /proc/$(systemctl show -p MainPID --value cups.service)/attr/apparmor/current"
            ).strip()
            assert label == "cupsd (enforce)", f"cupsd label: {label}"
        for m in (server, client):
            m.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

        # Device discovery runs every backend (smbspool as smb, cups-browsed's) under the profile.
        server.succeed("lpinfo -v")
        server.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

        # cupsd rewrites the legacy printcap through ProtectSystem when queues change.
        server.wait_until_succeeds("grep -q '^DeskjetLocal' /etc/printcap", timeout=60)
        server.succeed("lpadmin -p PrintcapProbe -E -v socket://127.0.0.1:9100 -m raw")
        server.wait_until_succeeds("grep -q '^PrintcapProbe' /etc/printcap", timeout=60)
        server.fail("journalctl -u cups.service -b | grep -i printcap | grep -iE 'unable|read-only'")
        server.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

        # Enforcement blocks: root may read /etc/shadow, the profile may not.
        server.fail("${pkgs.apparmor-bin-utils}/bin/aa-exec -p cupsd -- ${pkgs.pkgsStatic.busybox}/bin/cat /etc/shadow")
        server.succeed("journalctl -k --grep 'apparmor=\"DENIED\" operation=\"open\".*profile=\"cupsd\" name=\"/etc/shadow\"'")
      '';
    })
  ];
}
