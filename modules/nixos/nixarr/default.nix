# meta.description = "Media automation stack (Sonarr/Radarr/Bazarr/Prowlarr/Shelfmark/Transmission) behind a VPN"
{
  config,
  inputs,
  lib,
  ...
}: let
  inherit (config.networking) domain;
  inherit (config.nixarr.transmission) uiPort;

  # The gate handles logins, so the app's own is off and it must never listen beyond localhost.
  gatedSettings = {
    auth.method = "External";
    server.bindaddress = "localhost";
  };

  incompleteDir = "/data/fastmirror/torrents-incomplete";

  gatedApp = displayName: icon: {
    inherit displayName icon;
    groups = ["media_admins"];
    gate.enable = true;
  };
in {
  imports = [
    inputs.nixarr.nixosModules.default
    ./shelfmark.nix
  ];

  age.secrets = {
    vpn.file = ../../../secrets/vpn.age;
    # Login for Transmission's phone app, which cannot go through Kanidm.
    transmission-htpasswd = {
      file = ../../../secrets/${config.networking.hostName}/transmission_htpasswd.age;
      owner = config.services.nginx.user;
    };
  };

  # The VPN namespace forwards its services' ports from other devices straight to them, skipping nginx, and
  # Bazarr listens on every address. Drop them in the raw table, which runs before that forwarding.
  networking.firewall = let
    ports = lib.concatMapStringsSep "," toString [uiPort config.nixarr.bazarr.port config.nixarr.shelfmark.port];
    rule = "PREROUTING ! -i lo -p tcp -m multiport --dports ${ports} -j DROP";
  in {
    allowedTCPPorts = [config.nixarr.transmission.peerPort];
    extraCommands = ''
      ip46tables -t raw -D ${rule} 2>/dev/null || true
      ip46tables -t raw -I ${rule}
    '';
    extraStopCommands = ''
      ip46tables -t raw -D ${rule} 2>/dev/null || true
    '';
  };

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
        idle-seeding-limit = 600;
        idle-seeding-limit-enabled = true;
        ratio-limit = 3.0;
        ratio-limit-enabled = true;
        download-queue-size = 200;
        seed-queue-enabled = true;
        seed-queue-size = 200;
        # On the SSDs; finished torrents still move to the media dataset, so imports stay hardlinks.
        incomplete-dir = incompleteDir;
        preallocation = 0;
        rpc-host-whitelist-enabled = true;
        rpc-host-whitelist = "transmission.${domain}";
        peer-limit-global = 2000;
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
    bazarr.enable = true;

    # Adds the TRaSH Guides profiles alongside the existing ones; titles are moved to them by hand.
    recyclarr = {
      enable = true;
      configuration = let
        profiles = lib.mapAttrsToList (name: trash_id: {
          name = "${name} (Recyclarr)";
          inherit trash_id;
          reset_unmatched_scores.enabled = true;
        });

        # Accepts anything down to SD, best first, for titles that never had a 1080p release.
        bestAvailable = trash_id: hd: {
          name = "Best available (Recyclarr)";
          inherit trash_id;
          reset_unmatched_scores.enabled = true;
          upgrade = {
            allowed = true;
            until_quality = (lib.head hd).name;
            until_score = 10000;
          };
          qualities =
            hd
            ++ [
              {name = "HDTV-1080p";}
              {name = "Bluray-720p";}
              (web "720p")
              {name = "HDTV-720p";}
              {name = "Bluray-576p";}
              {name = "Bluray-480p";}
              {name = "DVD";}
              (web "480p")
              {name = "SDTV";}
            ];
        };
        web = resolution: {
          name = "WEB ${resolution}";
          qualities = ["WEBDL-${resolution}" "WEBRip-${resolution}"];
        };
        bluray1080 = {name = "Bluray-1080p";};
      in {
        radarr.radarr = {
          base_url = "http://localhost:${toString config.nixarr.radarr.port}";
          api_key = "!env_var RADARR_API_KEY";
          # Plex often fails to match release names that start with a site address.
          media_naming.movie = {
            rename = true;
            standard = "plex-tmdb";
          };
          quality_profiles =
            profiles {
              "HD Bluray + WEB" = "d1d67249d3890e49bc12e275d989a7e9";
              "Remux + WEB 2160p" = "fd161a61e3ab826d3a22d53f935696dd";
            }
            ++ [(bestAvailable "d1d67249d3890e49bc12e275d989a7e9" [bluray1080 (web "1080p")])];
          # The guide blocks x265 below 4K. Outscore its best x264 groups (1800) to prefer it instead.
          custom_formats = [
            {
              trash_ids = ["dc98083864ea246d05a42df0d05f81cc"]; # x265 (HD)
              assign_scores_to = map (name: {
                inherit name;
                score = 2000;
              }) ["HD Bluray + WEB (Recyclarr)" "Best available (Recyclarr)"];
            }
          ];
        };
        sonarr.sonarr = {
          base_url = "http://localhost:${toString config.nixarr.sonarr.port}";
          api_key = "!env_var SONARR_API_KEY";
          quality_profiles =
            profiles {
              "WEB-1080p" = "72dae194fc92bf828f32cde7744e51a1";
              "WEB-2160p" = "d1498e7d189fbe6c7110ceaabb7473e6";
            }
            ++ [(bestAvailable "72dae194fc92bf828f32cde7744e51a1" [(web "1080p") bluray1080])];
        };
      };
    };

    # exportarr for each *arr plus the VPN's wireguard exporter.
    exporters.enable = true;
  };

  services = {
    # Unscraped; node_exporter's systemd collector covers it.
    prometheus.exporters.systemd.enable = lib.mkForce false;

    sonarr.settings = gatedSettings;
    radarr.settings = gatedSettings;
    prowlarr.settings = gatedSettings;

    sso.apps = {
      sonarr = gatedApp "Sonarr" "${config.services.sonarr.package}/lib/sonarr/bin/UI/Content/Images/logo.svg";
      radarr = gatedApp "Radarr" "${config.services.radarr.package}/lib/radarr/UI/Content/Images/logo.svg";
      prowlarr = gatedApp "Prowlarr" "${config.services.prowlarr.package}/lib/prowlarr/UI/Content/Images/logo.svg";
      bazarr = gatedApp "Bazarr" "${config.nixarr.bazarr.package}/lib/bazarr/frontend/build/images/logo128.png";
      shelfmark = gatedApp "Shelfmark" "${config.nixarr.shelfmark.package}/libexec/frontend-dist/logo.png";
      transmission =
        gatedApp "Transmission" "${config.services.transmission.package}/share/transmission/public_html/images/favicon.svg"
        // {landing = "/transmission/web/";};
      # Seerr keeps its own Plex login, so its group only controls who sees the tile.
      seerr = {
        displayName = "Seerr";
        icon = "${config.nixarr.seerr.package}/share/public/os_icon.svg";
      };
    };

    nginx.virtualHosts = {
      # The web UI and phone apps share this path, so take either a gate session or the app's password.
      "transmission.${domain}".locations."= /transmission/rpc" = {
        proxyPass = "http://localhost:${toString uiPort}";
        extraConfig = ''
          satisfy any;
          auth_basic "Transmission";
          auth_basic_user_file ${config.age.secrets.transmission-htpasswd.path};
          proxy_set_header Authorization "";
          # Replaces the inherited 401 redirect to Kanidm, which an app cannot follow.
          error_page 418 = @redirectToAuth2ProxyLogin;
        '';
      };
      # nixarr's host-side proxies to the VPN namespace listen on 0.0.0.0, which would skip the gate.
      "127.0.0.1:${toString uiPort}".listen = lib.mkForce [
        {
          addr = "127.0.0.1";
          port = uiPort;
        }
      ];
      "127.0.0.1:${toString config.nixarr.wireguard.exporter.port}".listen = lib.mkForce [
        {
          addr = "127.0.0.1";
          inherit (config.nixarr.wireguard.exporter) port;
        }
      ];
    };

    localProxy.subDomains = let
      inherit (config.nixarr) radarr sonarr seerr prowlarr transmission bazarr;
    in {
      radarr = {inherit (radarr) port;};
      sonarr = {inherit (sonarr) port;};
      seerr = {inherit (seerr) port;};
      prowlarr = {inherit (prowlarr) port;};
      transmission = {port = transmission.uiPort;};
      bazarr = {
        inherit (bazarr) port;
        extraConfig.proxyWebsockets = true;
      };
    };
  };

  systemd = {
    tmpfiles.rules = ["d '${incompleteDir}' 0755 transmission media - -"];

    services.transmission = {
      unitConfig.RequiresMountsFor = [incompleteDir];
      serviceConfig = {
        # Every peer and open file counts, and the default soft limit is 1024.
        LimitNOFILE = 65536;
        # Killing it mid-write damages torrents, and flushing to the hard drives can take minutes.
        TimeoutStopSec = "10min";
      };
    };
  };
}
