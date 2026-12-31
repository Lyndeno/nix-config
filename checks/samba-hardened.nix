# Reruns nixpkgs' samba VM test (guest cifs mount of a read-only share) with
# our hardening module imported, then exercises what the sandbox could break:
# a writable guest share with "force user" (as on morpheus' paperless share), a
# password-authenticated share written as its own user, NetBIOS name lookups
# against nmbd and winbindd's ping. Samba logs to /var/log/samba, not the
# journal, so those are searched for refused syscalls.
{
  flake,
  pkgs,
  ...
}:
(pkgs.nixosTests.samba.extendNixOS {
  module = {lib, ...}: {
    imports = [flake.nixosModules.hardening];
    specialisation = lib.mkForce {};
  };
})
.extend {
  modules = [
    ({lib, ...}: {
      name = lib.mkForce "samba-hardened";
      meta.platforms = lib.mkForce ["x86_64-linux"];
      nodes = {
        server = {pkgs, ...}: {
          users.users = {
            consumer = {
              isSystemUser = true;
              group = "consumer";
            };
            alice.isNormalUser = true;
          };
          users.groups.consumer = {};
          systemd.tmpfiles.rules = [
            "d /var/lib/consume 0755 consumer consumer - -"
            "d /srv/alice 0700 alice users - -"
          ];
          services.samba.settings = {
            consume = {
              path = "/var/lib/consume";
              browseable = "yes";
              "read only" = "no";
              "guest ok" = "yes";
              "create mask" = "0644";
              "directory mask" = "0755";
              "force user" = "consumer";
              "force group" = "consumer";
            };
            alice = {
              path = "/srv/alice";
              "read only" = "no";
              "valid users" = "alice";
            };
          };
          environment.systemPackages = [pkgs.samba];
        };
        client = {pkgs, ...}: {
          environment.systemPackages = [pkgs.samba];
          environment.etc."samba/smb.conf".text = "[global]\n";
        };
      };
      testScript = lib.mkAfter ''
        server.succeed("printf 'pw\npw\n' | smbpasswd -a -s alice")

        # Guest write through the forced user: owner and mode come from samba, not our UMask.
        client.succeed("echo hello > /tmp/up && smbclient //server/consume -N -c 'put /tmp/up up; mkdir d; put /tmp/up d/up2; rename up renamed; ls'")
        assert server.succeed("stat -c '%U:%G %a' /var/lib/consume/renamed").strip() == "consumer:consumer 644"
        assert server.succeed("stat -c '%U:%G %a' /var/lib/consume/d").strip() == "consumer:consumer 755"
        client.succeed("smbclient //server/consume -N -c 'get renamed /tmp/down' && grep -q hello /tmp/down")
        client.succeed("smbclient //server/consume -N -c 'del d/up2; rmdir d; del renamed'")
        server.fail("ls /var/lib/consume/renamed")

        # Authenticated user: smbd's child must setuid to alice and write into her 0700 directory.
        client.succeed("smbclient //server/alice -U alice%pw -c 'put /tmp/up mine'")
        assert server.succeed("stat -c '%U %a' /srv/alice/mine").strip().split()[0] == "alice"
        client.fail("smbclient //server/alice -U alice%wrong -c ls")
        # A guest must not see alice's share.
        client.fail("smbclient //server/alice -N -c ls")

        # Outside the share paths stays read-only for smbd even as root.
        server.fail("nsenter -t $(systemctl show -p MainPID --value samba-smbd) -m sh -c 'touch /etc/x /root/x'")

        # nmbd answers a broadcast-free name query; winbindd answers its ping.
        client.log(client.succeed("nmblookup -U $(getent ahostsv4 server | awk 'NR==1{print $1}') --recursion SERVER"))
        server.succeed("wbinfo -p")
        client.succeed("smbclient -L server -N | grep -q consume")

        for unit in ("samba-smbd", "samba-nmbd", "samba-winbindd"):
            props = dict(
                l.split("=", 1)
                for l in server.succeed(
                    f"systemctl show -p ProtectSystem -p ProtectHome -p NoNewPrivileges -p CapabilityBoundingSet -p RestrictAddressFamilies {unit}"
                ).splitlines()
            )
            server.log(f"{unit}: {props}")
            assert props["NoNewPrivileges"] == "yes", props
            assert props["ProtectSystem"] == "strict", props
            assert props["ProtectHome"] == "yes", props
            assert "cap_sys_admin" not in props["CapabilityBoundingSet"], props
            assert "AF_PACKET" not in props["RestrictAddressFamilies"], props
        assert server.succeed("systemctl show -p CapabilityBoundingSet samba-nmbd").strip().count("cap_") == 1

        # Nothing was refused by the sandbox: samba logs errors itself.
        server.log(server.succeed("tail -n +1 /var/log/samba/log.* || true"))
        server.fail("grep -riE 'Operation not permitted|Permission denied|EPERM|Read-only file system' /var/log/samba/ | grep -v 'NT_STATUS_ACCESS_DENIED'")
      '';
    })
  ];
}
