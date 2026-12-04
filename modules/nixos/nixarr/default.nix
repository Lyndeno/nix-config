# meta.description = "Media automation stack (Sonarr/Radarr/Prowlarr/Transmission) behind a VPN"
{
  config,
  inputs,
  lib,
  ...
}: {
  imports = [
    inputs.nixarr.nixosModules.default
  ];

  age.secrets.vpn.file = ../../../secrets/vpn.age;

  networking.firewall.allowedTCPPorts = [config.nixarr.transmission.peerPort];

  nixarr = {
    enable = true;
    mediaDir = "/data/bigpool/media/nixarr";
    stateDir = "/data/bigpool/media/nixarr/.state/nixarr";

    vpn = {
      enable = true;
      wgConf = config.age.secrets.vpn.path;
    };

    transmission = {
      enable = true;
      vpn.enable = true;
      peerPort = 27607;
      extraAllowedIps = ["100.*"];
      extraSettings = {
        idle-seeding-limit = "600";
        idle-seeding-limit-enabled = true;
        ratio-limit = "3.0";
        ratio-limit-enabled = true;
        download-queue-size = 50;
        seed-queue-size = 50;
        preallocation = 0;
        rpc-host-whitelist-enabled = true;
        rpc-host-whitelist = "transmission.${config.networking.domain}";
        peer-limit-global = 1000;
        peer-limit-per-torrent = 500;
      };
    };

    radarr = {
      enable = true;
      exporter.listenAddr = "127.0.0.1";
    };
    sonarr = {
      enable = true;
      exporter.listenAddr = "127.0.0.1";
    };
    prowlarr = {
      enable = true;
      exporter.listenAddr = "127.0.0.1";
    };
    seerr.enable = true;

    # exportarr for each *arr plus the VPN's wireguard exporter.
    exporters.enable = true;
  };

  services = {
    # Unscraped; node_exporter's systemd collector covers it.
    prometheus.exporters.systemd.enable = lib.mkForce false;

    # nixarr's host-side proxy to the namespaced wireguard exporter listens on 0.0.0.0.
    nginx.virtualHosts."127.0.0.1:${toString config.nixarr.wireguard.exporter.port}".listen = lib.mkForce [
      {
        addr = "127.0.0.1";
        inherit (config.nixarr.wireguard.exporter) port;
      }
    ];

    localProxy.subDomains = let
      inherit (config.nixarr) radarr sonarr seerr prowlarr transmission;
    in {
      radarr = {inherit (radarr) port;};
      sonarr = {inherit (sonarr) port;};
      seerr = {inherit (seerr) port;};
      prowlarr = {inherit (prowlarr) port;};
      transmission = {port = transmission.uiPort;};
    };
  };
}
