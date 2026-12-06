# Reruns nixpkgs' vikunja VM test (sqlite and postgres over a unix socket, each
# behind nginx) with our hardening module imported, then checks the sandbox
# applies and that a user can register, log in and create a project, which
# writes to the database through the sandbox on both backends.
{
  flake,
  pkgs,
  ...
}:
(pkgs.nixosTests.vikunja.extendNixOS {
  module = {lib, ...}: {
    imports = [flake.nixosModules.hardening];
    specialisation = lib.mkForce {};
  };
})
  .extend {
  modules = [
    ({lib, ...}: {
      name = lib.mkForce "vikunja-hardened";
      testScript = lib.mkAfter ''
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
            out = m.succeed(f"curl -sf -H 'Authorization: Bearer {token}' {api}/projects")
            assert "hardened" in out, out
            m.succeed("systemctl is-active vikunja")
      '';
    })
  ];
}
