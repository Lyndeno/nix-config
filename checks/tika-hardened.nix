# Reruns nixpkgs' tika VM test with our hardening and apparmor modules imported
# (profile enforced), then checks the sandbox settings and the profile label
# apply and that Tika still extracts text over HTTP, through a zip and by OCR
# (JVM, child process, temp files, state dir), with no denials. The profile
# must block a read outside it.
{
  flake,
  pkgs,
  ...
}:
# A PNG of rendered text, for the OCR path.
let
  ocrImage = pkgs.runCommand "ocr.png" {nativeBuildInputs = [pkgs.netpbm];} "pbmtext -nomargins HELLO TIKA | pamscale 6 | pnmtopng > $out";
in
  (pkgs.nixosTests.tika.extendNixOS {
    module = {lib, ...}: {
      imports = with flake.nixosModules; [hardening apparmor];
      security.apparmorProfiles.defaultState = "enforce";
      specialisation = lib.mkForce {};
    };
  })
  .extend {
    modules = [
      ({lib, ...}: {
        name = lib.mkForce "tika-hardened";
        meta.platforms = lib.mkForce ["x86_64-linux"];
        # The profile modules add overlays, which a read-only test nixpkgs rejects.
        node.pkgsReadOnly = false;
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
          # OCR: an image goes through tesseract, spawned by the JVM
          out = machine.succeed("curl -sf -T ${ocrImage} -H 'Content-Type: image/png' -H 'X-Tika-OCRLanguage: eng' -H 'Accept: text/plain' http://localhost:9998/tika")
          assert "TIKA" in out.upper(), out

          # Confined, with no denials from normal operation.
          label = machine.succeed(
              "cat /proc/$(systemctl show -p MainPID --value tika)/attr/apparmor/current"
          ).strip()
          assert label == "tika (enforce)", f"tika label: {label}"
          machine.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

          # Enforcement actually blocks: root may read /etc/shadow, the profile may not.
          machine.fail("${pkgs.apparmor-bin-utils}/bin/aa-exec -p tika -- ${pkgs.pkgsStatic.busybox}/bin/cat /etc/shadow")
          machine.succeed("journalctl -k --grep 'apparmor=\"DENIED\" operation=\"open\".*profile=\"tika\" name=\"/etc/shadow\"'")
        '';
      })
    ];
  }
