# Reruns nixpkgs' acme-dns VM test (register, update, DNS TXT lookup over the
# real :53 and :8080 listeners) with our apparmor and hardening modules
# imported and the acme-dns profile in enforce mode, then checks the daemon
# carried the profile, nothing was denied, the unit's sandbox is in effect, and
# a read outside the profile is blocked.
{
  flake,
  pkgs,
  ...
}:
(pkgs.nixosTests.acme-dns.extendNixOS {
  module = {lib, ...}: {
    imports = with flake.nixosModules; [apparmor hardening];
    security.apparmorProfiles.defaultState = "enforce";
    # The boot-menu escape hatch is useless in a VM and doubles the build.
    specialisation = lib.mkForce {};
  };
})
  .extend {
  modules = [
    ({lib, ...}: {
      name = lib.mkForce "acme-dns-confined";
      meta.platforms = lib.mkForce ["x86_64-linux"];
      # The profile modules add overlays, which a read-only test nixpkgs rejects.
      node.pkgsReadOnly = false;
      testScript = lib.mkAfter ''
        pid = machine.succeed("systemctl show -p MainPID --value acme-dns").strip()
        label = machine.succeed(f"cat /proc/{pid}/attr/apparmor/current").strip()
        assert label == "acme-dns (enforce)", f"acme-dns label: {label}"
        machine.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

        # Hardening: only CAP_NET_BIND_SERVICE (bit 10) survives, nothing else is mounted visible.
        caps = machine.succeed(f"grep -E '^Cap(Eff|Bnd):' /proc/{pid}/status")
        assert caps.count("0000000000000400") == 2, f"caps: {caps}"
        props = machine.succeed("systemctl show acme-dns -p NoNewPrivileges -p ProtectSystem -p ProtectProc -p RestrictAddressFamilies -p MemoryDenyWriteExecute")
        for want in ("NoNewPrivileges=yes", "ProtectSystem=strict", "ProtectProc=invisible", "MemoryDenyWriteExecute=yes"):
            assert want in props, f"{want} missing: {props}"
        machine.succeed(f"grep -E 'NoNewPrivs:\\s+1' /proc/{pid}/status")

        # The sqlite database lives in the state dir the profile allows.
        machine.succeed("test -s /var/lib/private/acme-dns/acme-dns.db")

        # A TCP DNS query must work too (port 53 is bound for both protocols).
        machine.succeed("dig +tcp -t SOA @localhost acme-dns.home.arpa | grep -q admin.home.arpa")
        machine.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

        # Enforcement actually blocks: root may read /etc/shadow, the profile may not.
        # (aa-exec can't probe exec rules: the transition is checked by the caller.)
        machine.fail("${pkgs.apparmor-bin-utils}/bin/aa-exec -p acme-dns -- ${pkgs.pkgsStatic.busybox}/bin/cat /etc/shadow")
        machine.succeed("journalctl -k --grep 'apparmor=\"DENIED\" operation=\"open\".*profile=\"acme-dns\" name=\"/etc/shadow\"'")
      '';
    })
  ];
}
