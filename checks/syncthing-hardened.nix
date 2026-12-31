# Reruns nixpkgs' syncthing-folders scenario (three nodes: plain and encrypted
# folders, ignore patterns, unix-socket GUI) with our hardening module
# imported, then checks the sandbox settings really apply and what UMask does
# to synced files. nixpkgs' test runs in containers, which need the uid-range
# builder feature, so its nodes are reused here as VMs.
{
  flake,
  pkgs,
  ...
}:
pkgs.testers.runNixOSTest ({lib, ...}: let
  upstream = import "${pkgs.path}/nixos/tests/syncthing/folders.nix" {inherit lib pkgs;};
in {
  name = "syncthing-hardened";
  meta.platforms = ["x86_64-linux"];
  nodes = upstream.containers;
  defaults = {
    imports = [flake.nixosModules.hardening];
    specialisation = lib.mkForce {};
  };
  testScript = ''
    ${upstream.testScript}

    for m in (a, b, c):
        props = dict(
            l.split("=", 1)
            for l in m.succeed(
                "systemctl show -p ProtectSystem -p UMask -p RemoveIPC -p ProtectHome"
                " -p NoNewPrivileges -p RestrictAddressFamilies -p ProtectKernelLogs syncthing"
            ).splitlines()
        )
        assert props["NoNewPrivileges"] == "yes", props
        assert props["ProtectSystem"] == "full", props
        assert props["UMask"] == "0077", props
        assert props["RemoveIPC"] == "no", props
        assert props["ProtectHome"] == "no", props
        assert props["ProtectKernelLogs"] == "yes", props
        assert "AF_NETLINK" in props["RestrictAddressFamilies"], props

    # UMask=0077 does not narrow synced files: syncthing applies the source
    # file's mode explicitly, so they stay 0644 on the receiving side.
    assert b.succeed("stat -c %a /var/lib/syncthing/foo/a2b").strip() == "644"
    assert a.succeed("stat -c %a /var/lib/syncthing/foo/b2a").strip() == "644"
    assert a.succeed("stat -c %a /var/lib/syncthing/.config/syncthing/config.xml").strip() == "600"
  '';
})
