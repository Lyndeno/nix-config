# Reruns nixpkgs' headscale VM test (two peers plus a web server, MagicDNS) with our apparmor
# and hardening modules and the tailscaled profile applied, then drives the
# exec-heavy paths the base test skips: an advertised and selected exit node
# (iproute2 and iptables helpers) with real HTTP traffic from a third node forwarded
# through it, MagicDNS through both openresolv (peer1) and
# systemd-resolved (peer2), and a stop that runs `tailscaled --cleanup`.
# Finally checks the profile label, that nothing was denied, and that a read
# outside the profile is blocked.
{
  flake,
  pkgs,
  ...
}: let
  state = "enforce";
  peer = {lib, ...}: {
    imports = with flake.nixosModules; [apparmor hardening];
    security.apparmorProfiles.defaultState = state;
    # The boot-menu escape hatch is useless in a VM and doubles the build.
    specialisation = lib.mkForce {};
    services.tailscale.useRoutingFeatures = "both";
  };
in
  pkgs.nixosTests.headscale.extend {
    modules = [
      ({lib, ...}: {
        name = lib.mkForce "tailscaled-confined";
        meta.platforms = lib.mkForce ["x86_64-linux"];
        # The module adds an overlay, which a read-only test nixpkgs rejects.
        node.pkgsReadOnly = false;
        nodes = {
          peer1 = peer;
          peer2 = {
            imports = [peer];
            services.resolved.enable = true;
          };
          server = {
            services.nginx = {
              enable = true;
              virtualHosts.default = {
                default = true;
                locations."/".return = "200 ok";
              };
            };
            networking.firewall.allowedTCPPorts = [80];
          };
        };
        # The base test runs `tailscale up` without waiting for the daemon.
        testScript = lib.mkMerge [
          (lib.mkBefore ''
            start_all()
            server.wait_for_unit("nginx")
            peer1.wait_for_unit("tailscaled")
            peer2.wait_for_unit("tailscaled")
          '')
          (lib.mkAfter ''
            # MagicDNS: peer2 resolves through resolved, peer1 through openresolv.
            peer2.wait_until_succeeds("resolvectl query peer1.tailnet")
            peer1.wait_until_succeeds("getent hosts peer2.tailnet")

            # Exit node: peer1 advertises, headscale approves, peer2 selects it.
            # tailscaled installs the netfilter rules and policy routes by exec.
            peer1.succeed("tailscale set --advertise-exit-node")
            peer1_ts = peer1.succeed("tailscale ip -4").strip()
            peer2_ts = peer2.succeed("tailscale ip -4").strip()
            peer1_lan = peer1.succeed("ip -4 -o addr show dev eth1").split()[3].split("/")[0]
            server_lan = server.succeed("ip -4 -o addr show dev eth1").split()[3].split("/")[0]
            node_id = headscale.succeed(
                "headscale nodes list -o json | ${pkgs.jq}/bin/jq -r '.[] | select(.given_name==\"peer1\") | .id'"
            ).strip()
            headscale.wait_until_succeeds(f"headscale nodes approve-routes -i {node_id} -r 0.0.0.0/0,::/0")
            peer2.wait_until_succeeds(f"tailscale set --exit-node={peer1_ts}")
            peer2.wait_until_succeeds("ip route show table 52 | grep -q '^default dev tailscale0'")
            peer1.succeed("iptables -S ts-forward")
            peer1.succeed("iptables -t nat -S ts-postrouting | grep -q MASQUERADE")
            # Real traffic: tailscaled drops exit-node traffic to peer1's directly connected
            # LANs ("guest wifi" filter), so the server is reached by an address routed via it.
            server.succeed("ip addr add 203.0.113.10/32 dev lo")
            peer1.succeed(f"ip route add 203.0.113.10/32 via {server_lan} dev eth1")
            assert peer2.succeed("curl -sS -m 10 http://203.0.113.10/").strip() == "ok"
            server.succeed(f"grep -q '^{peer1_lan} ' /var/log/nginx/access.log")
            server.fail(f"grep -q '^{peer2_ts} ' /var/log/nginx/access.log")
            peer2.succeed("tailscale set --exit-node=")
            peer2.fail("curl -sS -m 5 http://203.0.113.10/")

            # A stop runs ExecStopPost (tailscaled --cleanup) and must remove the
            # interface and rules; a restart brings them back.
            peer1.succeed("systemctl stop tailscaled")
            assert peer1.succeed("systemctl show -p Result --value tailscaled").strip() == "success"
            peer1.fail("ip link show tailscale0")
            peer1.fail("iptables -S ts-forward")
            peer1.succeed("systemctl start tailscaled")
            peer1.succeed("systemctl restart tailscaled")
            peer1.wait_until_succeeds("tailscale ping peer2")
            peer1.wait_until_succeeds("iptables -S ts-forward")

            for m in (peer1, peer2):
                pid = m.succeed("systemctl show -p MainPID --value tailscaled").strip()
                label = m.succeed(f"cat /proc/{pid}/attr/apparmor/current").strip()
                assert label == "tailscaled (${state})", f"{m.name} label: {label}"
                m.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

            # Enforcement actually blocks: root may read /etc/shadow, the profile may not.
            # (aa-exec can't probe exec rules: the transition is checked by the caller.)
            peer1.fail("${pkgs.apparmor-bin-utils}/bin/aa-exec -p tailscaled -- ${pkgs.pkgsStatic.busybox}/bin/cat /etc/shadow")
            peer1.succeed("journalctl -k --grep 'apparmor=\"DENIED\" operation=\"open\".*profile=\"tailscaled\" name=\"/etc/shadow\"'")
          '')
        ];
      })
    ];
  }
