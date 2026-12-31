# nixpkgs' udisks2 test attaches a USB stick fetched from nixos.org, which
# now 404s, so this builds a FAT image in the guest and attaches it with a
# loop device instead. Mounts, writes and unmounts it as an unprivileged user
# with the hardening module imported, then checks the sandbox settings apply.
{
  flake,
  pkgs,
  ...
}:
pkgs.testers.nixosTest {
  name = "udisks2-hardened";
  meta.platforms = ["x86_64-linux"];

  nodes.machine = {lib, ...}: {
    imports = [flake.nixosModules.hardening "${pkgs.path}/nixos/tests/common/user-account.nix"];
    specialisation = lib.mkForce {};

    services.udisks2.enable = true;
    environment.systemPackages = [pkgs.dosfstools pkgs.mtools];
    security.polkit.extraConfig = ''
      polkit.addRule(function(action, subject) {
        if (subject.user == "alice") return "yes";
      });
    '';
  };

  testScript = ''
    machine.wait_for_unit("multi-user.target")
    machine.systemctl("start udisks2")
    machine.wait_for_unit("udisks2.service")

    props = dict(
        l.split("=", 1)
        for l in machine.succeed(
            "systemctl show -p NoNewPrivileges -p MemoryDenyWriteExecute -p RestrictAddressFamilies"
            " -p IPAddressDeny -p CapabilityBoundingSet -p ProtectSystem -p PrivateTmp udisks2"
        ).splitlines()
    )
    assert props["NoNewPrivileges"] == "yes", props
    assert props["MemoryDenyWriteExecute"] == "yes", props
    assert "AF_INET" not in props["RestrictAddressFamilies"], props
    assert props["IPAddressDeny"] != "", props
    assert "cap_sys_admin" in props["CapabilityBoundingSet"], props
    assert "cap_net_admin" not in props["CapabilityBoundingSet"], props
    # No mount namespace, or the user would not see udisks' mounts.
    assert props["ProtectSystem"] == "no", props
    assert props["PrivateTmp"] == "no", props

    machine.succeed("dd if=/dev/zero of=/root/stick.img bs=1M count=16")
    machine.succeed("mkfs.vfat -n USBSTICK /root/stick.img")
    machine.succeed("echo 'Hello World' > /tmp/test.txt && mcopy -i /root/stick.img /tmp/test.txt ::test.txt")

    out = machine.succeed("udisksctl loop-setup -f /root/stick.img")
    dev = out.split(" as ")[1].strip().rstrip(".")
    machine.wait_until_succeeds(f"udisksctl info -b {dev} | grep 'IdLabel:.*USBSTICK'")

    machine.succeed(f"su - alice -c 'udisksctl mount -b {dev}'")
    machine.succeed("su - alice -c 'grep -q \"Hello World\" /run/media/alice/USBSTICK/test.txt'")
    machine.succeed("su - alice -c 'echo foo > /run/media/alice/USBSTICK/bar.txt'")
    # Seen from outside udisksd, so the mount is not confined to a namespace.
    machine.succeed("findmnt /run/media/alice/USBSTICK")

    machine.succeed(f"su - alice -c 'udisksctl unmount -b {dev}'")
    machine.fail("[ -d /run/media/alice/USBSTICK ]")
    machine.succeed(f"udisksctl loop-delete -b {dev}")

    machine.succeed("systemctl is-active udisks2")
    machine.fail("journalctl -u udisks2 -b | grep -iE 'operation not permitted|seccomp|denied'")
  '';
}
