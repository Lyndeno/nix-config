# nixpkgs' nscd test needs sockdump (bcc and kernel headers) and exercises
# glibc nscd and unscd as well, so this is a smaller one: lookups that can only
# succeed through the nscd socket (getent with /etc/hosts and nsswitch.conf
# redirected away, as in nixpkgs' test), then a non-root user doing the same,
# with the hardening module imported and the sandbox settings checked.
{
  flake,
  pkgs,
  ...
}:
pkgs.testers.nixosTest {
  name = "nscd-hardened";
  meta.platforms = ["x86_64-linux"];

  nodes.machine = {lib, ...}: {
    imports = [flake.nixosModules.hardening "${pkgs.path}/nixos/tests/common/user-account.nix"];
    specialisation = lib.mkForce {};
    networking.extraHosts = ''
      2001:db8::1 somehost.test
      192.0.2.1 somehost.test
    '';
  };

  testScript = let
    getent = pkgs.writeScript "getent-without-etc-hosts" ''
      export NIX_REDIRECTS=/etc/hosts=/dev/null:/etc/nsswitch.conf=/dev/null
      export LD_PRELOAD=${pkgs.libredirect}/lib/libredirect.so
      exec getent "$@"
    '';
  in ''
    machine.wait_for_unit("nscd.service")

    props = dict(
        l.split("=", 1)
        for l in machine.succeed(
            "systemctl show -p NoNewPrivileges -p MemoryDenyWriteExecute -p PrivateDevices"
            " -p ProtectKernelTunables -p RestrictAddressFamilies -p CapabilityBoundingSet"
            " -p SystemCallFilter -p UMask -p User nscd.service"
        ).splitlines()
    )
    assert props["User"] == "nscd", props
    assert props["NoNewPrivileges"] == "yes", props
    assert props["MemoryDenyWriteExecute"] == "yes", props
    assert props["PrivateDevices"] == "yes", props
    assert props["ProtectKernelTunables"] == "yes", props
    assert "AF_PACKET" not in props["RestrictAddressFamilies"], props
    assert props["CapabilityBoundingSet"] == "", props
    assert props["UMask"] == "0077", props

    # Via the nscd socket only, as root and as an unprivileged user.
    out = machine.succeed("${getent} ahosts somehost.test")
    assert "192.0.2.1" in out and "2001:db8::1" in out, out
    assert "somehost.test" in machine.succeed("${getent} hosts 192.0.2.1")
    out = machine.succeed("su alice -c '${getent} ahostsv4 somehost.test'")
    assert "192.0.2.1" in out, out
    # nss-myhostname is an external NSS module that only nscd can load here.
    assert "127.0.0.1" in machine.succeed("su alice -c 'getent ahostsv4 foobar.localhost'")
    machine.succeed("systemctl is-active nscd.service")
    machine.fail("journalctl -u nscd.service -b | grep -iE 'operation not permitted|seccomp|permission denied'")
  '';
}
