# End-to-end test for iwd, which nixpkgs has none of: mac80211_hwsim provides
# two simulated radios, hostapd serves a WPA2-PSK network on one and iwd joins
# it from the other with iwctl, then pings the AP. It runs with our apparmor
# (enforce) and hardening modules, then checks iwd carried its profile, nothing
# was denied, and the profile blocks a read outside it.
{
  flake,
  pkgs,
  ...
}: let
  # Throwaway test-only value.
  passphrase = "nixos-test-passphrase";
in
  pkgs.testers.runNixOSTest {
    name = "iwd-confined";
    meta.platforms = ["x86_64-linux"];
    # The module adds an overlay, which a read-only test nixpkgs rejects.
    node.pkgsReadOnly = false;

    nodes.machine = {
      lib,
      pkgs,
      ...
    }: {
      imports = with flake.nixosModules; [apparmor hardening];

      security.apparmorProfiles.defaultState = "enforce";
      # The boot-menu escape hatch is useless in a VM and doubles the build.
      specialisation = lib.mkForce {};

      boot.kernelModules = ["mac80211_hwsim"];

      # Access point on wlan0.
      services.hostapd = {
        enable = true;
        radios.wlan0 = {
          band = "2g";
          channel = 6;
          countryCode = "US";
          networks.wlan0 = {
            ssid = "nixos-test";
            authentication = {
              mode = "wpa2-sha256";
              wpaPassword = passphrase;
            };
          };
        };
      };

      # Client on wlan1; the AP's radio is not iwd's to manage.
      networking = {
        wireless.iwd = {
          # The VM test framework disables wifi with mkVMOverride.
          enable = lib.mkOverride 0 true;
          settings.General.EnableNetworkConfiguration = false;
        };
        useNetworkd = true;
        useDHCP = false;
      };
      systemd = {
        services.iwd.serviceConfig.ExecStart = [
          ""
          "${pkgs.iwd}/libexec/iwd -I wlan0"
        ];
        network.networks = {
          "10-ap" = {
            matchConfig.Name = "wlan0";
            address = ["192.168.1.1/24"];
            networkConfig.ConfigureWithoutCarrier = true;
          };
          "20-client" = {
            matchConfig.Name = "wlan1";
            address = ["192.168.1.2/24"];
          };
        };
      };

      system.stateVersion = "25.11";
    };

    testScript = ''
      machine.wait_for_unit("hostapd.service")
      machine.wait_for_unit("iwd.service")
      machine.wait_until_succeeds("iwctl station wlan1 scan; iwctl station wlan1 get-networks | grep nixos-test", timeout=60)

      machine.succeed("iwctl --passphrase ${passphrase} station wlan1 connect nixos-test")
      machine.wait_until_succeeds("iwctl station wlan1 show | grep -E 'State +connected'", timeout=60)
      machine.wait_until_succeeds("ping -c 1 -I 192.168.1.2 192.168.1.1", timeout=60)
      machine.succeed("test -f '/var/lib/iwd/nixos-test.psk'")

      label = machine.succeed(
          "cat /proc/$(systemctl show -p MainPID --value iwd)/attr/apparmor/current"
      ).strip()
      expected = "iwd (enforce)"
      assert label == expected, f"iwd label: {label}"
      machine.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

      # Enforcement actually blocks: root may read /etc/shadow, the profile may not.
      # (aa-exec can't probe exec rules: the transition is checked by the caller.)
      machine.fail("${pkgs.apparmor-bin-utils}/bin/aa-exec -p iwd -- ${pkgs.pkgsStatic.busybox}/bin/cat /etc/shadow")
      machine.succeed("journalctl -k --grep 'apparmor=\"DENIED\" operation=\"open\".*profile=\"iwd\" name=\"/etc/shadow\"'")
    '';
  }
