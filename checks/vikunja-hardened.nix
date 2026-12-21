# Reruns nixpkgs' vikunja VM test (sqlite and postgres over a unix socket, each
# behind nginx) with our hardening and apparmor modules imported (profile
# enforced), then checks the sandbox applies and that a user can register, log
# in, create a project and upload an attachment on both backends, with no
# denials. The profile must block a read outside it.
{
  flake,
  pkgs,
  ...
}:
(pkgs.nixosTests.vikunja.extendNixOS {
  module = {lib, ...}: {
    imports = with flake.nixosModules; [hardening apparmor];
    security.apparmorProfiles.defaultState = "enforce";
    specialisation = lib.mkForce {};
  };
})
  .extend {
  modules = [
    ({lib, ...}: {
      name = lib.mkForce "vikunja-hardened";
      meta.platforms = lib.mkForce ["x86_64-linux"];
      # The profile modules add overlays, which a read-only test nixpkgs rejects.
      node.pkgsReadOnly = false;
      testScript = lib.mkAfter ''
        import json

        for m, port in ((vikunjaSqlite, 3456), (vikunjaPostgresql, 9090)):
            props = dict(
                l.split("=", 1)
                for l in m.succeed(
                    "systemctl show -p ProtectSystem -p NoNewPrivileges -p MemoryDenyWriteExecute"
                    " -p RestrictAddressFamilies -p PrivateDevices -p SystemCallFilter vikunja"
                ).splitlines()
            )
            assert props["NoNewPrivileges"] == "yes", props
            assert props["ProtectSystem"] == "strict", props
            assert props["MemoryDenyWriteExecute"] == "yes", props
            assert "AF_NETLINK" not in props["RestrictAddressFamilies"], props

            api = f"http://localhost:{port}/api/v1"
            m.succeed(
                f"curl -sf -H 'Content-Type: application/json' {api}/register"
                " -d '{\"username\":\"alice\",\"email\":\"alice@example.com\",\"password\":\"correct-horse-battery\"}'"
            )
            token = m.succeed(
                f"curl -sf -H 'Content-Type: application/json' {api}/login"
                " -d '{\"username\":\"alice\",\"password\":\"correct-horse-battery\"}'"
                " | ${pkgs.jq}/bin/jq -r .token"
            ).strip()
            out = m.succeed(
                f"curl -sf -X PUT -H 'Content-Type: application/json' -H 'Authorization: Bearer {token}' {api}/projects"
                " -d '{\"title\":\"hardened\"}'"
            )
            assert "hardened" in out, out
            # An upload is written under the state dir's files/.
            project = json.loads(out)["id"]
            task = json.loads(m.succeed(
                f"curl -sf -X PUT -H 'Content-Type: application/json' -H 'Authorization: Bearer {token}' {api}/projects/{project}/tasks"
                " -d '{\"title\":\"attach\"}'"
            ))["id"]
            m.succeed("echo attached > /tmp/a.txt")
            out = m.succeed(f"curl -sf -X PUT -H 'Authorization: Bearer {token}' -F files=@/tmp/a.txt {api}/tasks/{task}/attachments")
            assert "a.txt" in out, out
            m.succeed("find /var/lib/private/vikunja/files -type f | grep .")
            out = m.succeed(f"curl -sf -H 'Authorization: Bearer {token}' {api}/projects")
            assert "hardened" in out, out
            m.succeed("systemctl is-active vikunja")

            # Confined, with no denials from normal operation.
            label = m.succeed(
                "cat /proc/$(systemctl show -p MainPID --value vikunja)/attr/apparmor/current"
            ).strip()
            assert label == "vikunja (enforce)", f"vikunja label: {label}"
            m.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

            # Enforcement actually blocks: root may read /etc/shadow, the profile may not.
            m.fail("${pkgs.apparmor-bin-utils}/bin/aa-exec -p vikunja -- ${pkgs.pkgsStatic.busybox}/bin/cat /etc/shadow")
            m.succeed("journalctl -k --grep 'apparmor=\"DENIED\" operation=\"open\".*profile=\"vikunja\" name=\"/etc/shadow\"'")
      '';
    })
  ];
}
