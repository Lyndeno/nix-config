# Reruns nixpkgs' avahi VM test (mDNS resolution, DNS-SD publish/browse and
# nss-mdns between two nodes) with our apparmor and hardening modules imported
# and the avahi-daemon profile in enforce mode, then checks each daemon carried
# the profile and nothing was denied, then that a read outside it is blocked.
{
  flake,
  pkgs,
  ...
}:
(pkgs.nixosTests.avahi.extendNixOS {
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
      name = lib.mkForce "avahi-confined";
      meta.platforms = lib.mkForce ["x86_64-linux"];
      # The module adds an overlay, which a read-only test nixpkgs rejects.
      node.pkgsReadOnly = false;
      testScript = lib.mkAfter ''
        for m in (one, two):
            pid = m.succeed("systemctl show -p MainPID --value avahi-daemon").strip()
            label = m.succeed(f"cat /proc/{pid}/attr/apparmor/current").strip()
            assert label == "avahi-daemon (enforce)", f"avahi-daemon label: {label}"
            # Every avahi-daemon process (it forks none here) and its label.
            m.log(m.succeed("ps -eo pid,ppid,user,label,args | grep '[a]vahi-daemon'"))
            m.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

        # Enforcement actually blocks: root may read /etc/shadow, the profile may not.
        # (aa-exec can't probe exec rules: the transition is checked by the caller.)
        one.fail("${pkgs.apparmor-bin-utils}/bin/aa-exec -p avahi-daemon -- ${pkgs.pkgsStatic.busybox}/bin/cat /etc/shadow")
        one.succeed("journalctl -k --grep 'apparmor=\"DENIED\" operation=\"open\".*profile=\"avahi-daemon\" name=\"/etc/shadow\"'")
      '';
    })
  ];
}
