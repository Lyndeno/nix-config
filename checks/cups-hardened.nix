# Reruns nixpkgs' printing-service scenario (a server sharing a printer and a
# client with remote queues, printing PDF, PS, PNG and text through cupsd's
# filters) with our hardening module imported on both nodes, then checks the
# sandbox settings really apply. The USB backend and real printers are not
# exercised: the shared queue points at a fake usb:// device.
{
  flake,
  pkgs,
  ...
}:
(pkgs.nixosTests.printing-service.extendNixOS {
  module = {lib, ...}: {
    imports = [flake.nixosModules.hardening];
    specialisation = lib.mkForce {};
  };
})
.extend {
  modules = [
    ({lib, ...}: {
      name = lib.mkForce "cups-hardened";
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
      '';
    })
  ];
}
