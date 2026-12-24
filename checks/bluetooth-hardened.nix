# nixpkgs has no bluetooth test, so this makes one: a virtual controller
# (bluez's btvirt, over the kernel's hci_vhci) lets bluetoothd start, power the
# controller on and scan with the hardening module imported, then checks the
# sandbox settings apply. Pairing and real radios are not exercised.
{
  flake,
  pkgs,
  ...
}: let
  # bluez only builds btvirt with --enable-testing and does not install it.
  btvirt = pkgs.bluez.overrideAttrs (old: {
    configureFlags = old.configureFlags ++ ["--enable-testing"];
    postBuild = (old.postBuild or "") + "make emulator/btvirt\n";
    postInstall = (old.postInstall or "") + "install -Dm755 emulator/btvirt $out/bin/btvirt\n";
  });
in
  pkgs.testers.nixosTest {
    name = "bluetooth-hardened";
    meta.platforms = ["x86_64-linux"];

    nodes.machine = {lib, ...}: {
      imports = [flake.nixosModules.hardening];
      specialisation = lib.mkForce {};

      hardware.bluetooth.enable = true;
      boot.kernelModules = ["hci_vhci"];
      environment.systemPackages = [btvirt];
    };

    testScript = ''
      machine.wait_for_unit("multi-user.target")
      machine.succeed("systemd-run --unit=btvirt btvirt -l1")
      machine.wait_until_succeeds("test -d /sys/class/bluetooth/hci0")
      machine.wait_for_unit("bluetooth.service")

      props = dict(
          l.split("=", 1)
          for l in machine.succeed(
              "systemctl show -p ProtectClock -p ProtectKernelLogs -p ProtectHostname -p RemoveIPC"
              " -p PrivateDevices -p RestrictAddressFamilies -p IPAddressDeny -p NoNewPrivileges"
              " -p MemoryDenyWriteExecute bluetooth.service"
          ).splitlines()
      )
      for k in ("ProtectClock", "ProtectKernelLogs", "ProtectHostname", "RemoveIPC", "NoNewPrivileges", "MemoryDenyWriteExecute"):
          assert props[k] == "yes", (k, props)
      assert props["PrivateDevices"] == "no", props
      assert "AF_BLUETOOTH" in props["RestrictAddressFamilies"], props
      assert "AF_PACKET" not in props["RestrictAddressFamilies"], props

      machine.wait_until_succeeds("bluetoothctl list | grep -i controller")
      machine.succeed("bluetoothctl power on")
      machine.wait_until_succeeds("bluetoothctl show | grep 'Powered: yes'")
      machine.succeed("bluetoothctl --timeout 3 scan on")
      machine.succeed("systemctl is-active bluetooth.service")
      machine.fail("journalctl -u bluetooth.service -b | grep -iE 'operation not permitted|seccomp|permission denied'")
    '';
  }
