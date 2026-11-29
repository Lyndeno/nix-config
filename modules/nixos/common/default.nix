# meta.description = "Base system shared by all hosts: Nix, security, systemd-networkd, Tailscale, hostMeta"
{inputs, ...}: {
  config,
  pkgs,
  lib,
  ...
}: {
  imports = [
    inputs.agenix.nixosModules.default
    inputs.self.nixosModules.host-meta
  ];

  i18n.defaultLocale = "en_CA.UTF-8";
  boot = {
    tmp.cleanOnBoot = true;
    swraid.enable = false;
  };
  environment.systemPackages = with pkgs; [
    #nh
    screen
  ];
  networking = {
    useDHCP = false;
    useNetworkd = true;
    dhcpcd.enable = false;
    firewall = {
      interfaces = {
        "${config.services.tailscale.interfaceName}" = {
          allowedTCPPorts = config.services.openssh.ports;
        };
      };
    };
  };

  nix = {
    optimise.automatic = config.nix.enable;
    settings = {
      trusted-users = [
        "root"
        "@wheel"
      ];
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      always-allow-substitutes = true;
    };
    gc = {
      automatic = config.nix.enable;
      dates = lib.mkDefault "weekly";
      options = lib.mkDefault "--delete-older-than 60d";
    };
    registry.nixpkgs.flake = inputs.nixpkgs;
    nixPath = ["nixpkgs=${inputs.nixpkgs}"];
  };

  security = {
    sudo = {
      enable = false;
      execWheelOnly = true;
    };
    run0 = {
      enable = true;
      enableSudoAlias = true;
      wheelNeedsPassword = false;
    };
    pam = {
      u2f = {
        enable = true;
        settings.cue = true;
      };
      #enableSSHAgentAuth = true;
    };
    polkit.enable = true;
  };

  systemd = {
    network.enable = true;
    settings.Manager = {
      DefaultTimeoutStopSec = "10s";
    };

    # libstdc++'s std::chrono (used by waybar's clock) only reads tzdata from
    # /usr/share/zoneinfo, otherwise it falls back to an older copy embedded in
    # the library, which misses recent rule changes (e.g. Alberta dropping DST).
    tmpfiles.rules = [
      "L+ /usr/share/zoneinfo - - - - /etc/zoneinfo"
    ];
  };

  services = {
    tailscale.enable = true;
    dbus.implementation = "broker";
    openssh = {
      enable = true;
      startWhenNeeded = true;
      settings = {
        # Disable password authentication
        KbdInteractiveAuthentication = false;
        PasswordAuthentication = false;
        PermitRootLogin = "no";
      };
      openFirewall = false;
    };
  };

  users = let
    keys = (import ../../../pubKeys.nix).lsanche;
  in {
    groups.media = {};
    users.lsanche = {
      isNormalUser = true;
      description = "Lyndon Sanche";
      uid = 1000;
      initialPassword = "test";
      extraGroups = [
        "wheel"
        "media"
        (lib.mkIf config.programs.wireshark.enable "wireshark")
        "libvirtd"
        "dialout"
        "plugdev"
        "uaccess"
      ];
      shell = lib.mkIf config.programs.fish.enable config.programs.fish.package;
      openssh.authorizedKeys.keys = [
        (lib.mkIf (keys ? ${config.networking.hostName}) keys.${config.networking.hostName})
      ];
    };
  };
}
