# Reruns nixpkgs' tika VM test with our hardening module imported, then checks
# the sandbox settings apply and that Tika still extracts text from a document
# sent over HTTP (the JVM, its temp files and the state dir under the sandbox).
{
  flake,
  pkgs,
  ...
}:
(pkgs.nixosTests.tika.extendNixOS {
  module = {lib, ...}: {
    imports = [flake.nixosModules.hardening];
    specialisation = lib.mkForce {};
  };
})
  .extend {
  modules = [
    ({lib, ...}: {
      name = lib.mkForce "tika-hardened";
      testScript = lib.mkAfter ''
        props = dict(
            l.split("=", 1)
            for l in machine.succeed(
                "systemctl show -p ProtectSystem -p NoNewPrivileges -p MemoryDenyWriteExecute"
                " -p RestrictAddressFamilies -p PrivateDevices -p CapabilityBoundingSet tika"
            ).splitlines()
        )
        assert props["NoNewPrivileges"] == "yes", props
        assert props["ProtectSystem"] == "strict", props
        assert props["MemoryDenyWriteExecute"] == "no", props
        assert "AF_NETLINK" not in props["RestrictAddressFamilies"], props

        machine.succeed("echo 'hello from tika' > /tmp/doc.txt")
        out = machine.succeed("curl -sf -T /tmp/doc.txt -H 'Accept: text/plain' http://localhost:9998/tika")
        assert "hello from tika" in out, out
        out = machine.succeed("curl -sf -T /tmp/doc.txt http://localhost:9998/detect/stream")
        assert out.strip() == "text/plain", out
        # A parse that needs the work directory: a zip is unpacked recursively.
        machine.succeed("cd /tmp && ${pkgs.zip}/bin/zip d.zip doc.txt")
        out = machine.succeed("curl -sf -T /tmp/d.zip http://localhost:9998/rmeta/text")
        assert "hello from tika" in out, out
        machine.succeed("systemctl is-active tika")
      '';
    })
  ];
}
