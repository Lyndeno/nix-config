# cups-browsed discovers a printer shared by another host over DNS-SD and
# creates a local queue for it, running with our apparmor (enforce) and
# hardening modules. Then checks the daemon carried its profile, nothing was
# denied, and the profile blocks a read outside it.
{
  flake,
  pkgs,
  ...
}:
pkgs.testers.runNixOSTest {
  name = "cups-browsed-confined";
  meta.platforms = ["x86_64-linux"];
  # The module adds an overlay, which a read-only test nixpkgs rejects.
  node.pkgsReadOnly = false;

  nodes = let
    avahi = {
      enable = true;
      nssmdns4 = true;
      openFirewall = true;
    };
  in {
    server = {
      services.avahi =
        avahi
        // {
          settings.publish = {
            disable-publishing = false;
            disable-user-service-publishing = false;
            publish-addresses = true;
          };
        };
      services.printing = {
        enable = true;
        stateless = true;
        browsing = true;
        defaultShared = true;
        openFirewall = true;
        listenAddresses = ["*:631"];
        extraConf = ''
          <Location />
            Order allow,deny
            Allow from all
          </Location>
        '';
      };
      hardware.printers.ensurePrinters = [
        {
          name = "DeskjetShared";
          deviceUri = "usb://foobar/printers/foobar";
          model = "drv:///sample.drv/deskjet.ppd";
        }
      ];
    };

    client = {lib, ...}: {
      imports = with flake.nixosModules; [apparmor hardening];

      security.apparmorProfiles.defaultState = "enforce";
      # The boot-menu escape hatch is useless in a VM and doubles the build.
      specialisation = lib.mkForce {};

      services.avahi = avahi;
      services.printing = {
        enable = true;
        stateless = true;
        # Orders cups-browsed after cupsd so its config symlinks exist.
        startWhenNeeded = false;
        browsed.enable = true;
        browsedConf = ''
          BrowseRemoteProtocols dnssd
          CreateRemoteCUPSPrinterQueues Yes
          CreateIPPPrinterQueues No
          LocalQueueNamingRemoteCUPS RemoteName
        '';
      };
    };
  };

  testScript = ''
    start_all()
    server.wait_for_unit("cups.service")
    server.wait_for_unit("avahi-daemon.service")
    client.wait_for_unit("cups-browsed.service")

    try:
        client.wait_until_succeeds("lpstat -v | grep -x 'device for DeskjetShared: .*'", timeout=90)
    except Exception:
        print(client.execute("avahi-browse -a -t -r; journalctl -u cups-browsed --no-pager; journalctl -k --grep apparmor --no-pager; systemctl status cups-browsed --no-pager")[1])
        print(server.execute("avahi-browse -a -t -r; lpstat -v; systemctl status cups avahi-daemon --no-pager")[1])
        raise
    print(client.succeed("lpstat -v; lpstat -p"))
    # Only the browsedConf naming option produces this exact name.
    client.succeed("lpstat -p DeskjetShared")

    label = client.succeed(
        "cat /proc/$(systemctl show -p MainPID --value cups-browsed)/attr/apparmor/current"
    ).strip()
    assert label == "cups-browsed (enforce)", f"cups-browsed label: {label}"
    client.fail("journalctl -k --grep 'apparmor=\"DENIED\"'")

    # Enforcement actually blocks: root may read /etc/shadow, the profile may not.
    # (aa-exec can't probe exec rules: the transition is checked by the caller.)
    client.fail("${pkgs.apparmor-bin-utils}/bin/aa-exec -p cups-browsed -- ${pkgs.pkgsStatic.busybox}/bin/cat /etc/shadow")
    client.succeed("journalctl -k --grep 'apparmor=\"DENIED\" operation=\"open\".*profile=\"cups-browsed\" name=\"/etc/shadow\"'")
  '';
}
