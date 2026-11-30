# meta.description = "Prometheus, exporters and provisioned Grafana dashboards"
{
  config,
  lib,
  pkgs,
  ...
}: let
  exp = config.services.prometheus.exporters;
  inherit (config.networking) domain;
  local = port: "127.0.0.1:${toString port}";

  # Immich defaults to 8081/8082, and 8082 is Hydra's queue runner here.
  immichMetricsPorts = {
    api = 8084;
    microservices = 8085;
  };

  probes =
    lib.mapAttrsToList (_: v: {
      service = v.subDomain;
      url = "https://${v.subDomain}.${domain}/";
    })
    config.services.localProxy.subDomains
    ++ lib.optional config.services.plex.enable {
      service = "plex";
      url = "http://127.0.0.1:32400/identity";
    }
    ++ lib.optional config.services.home-assistant.enable {
      service = "home-assistant";
      url = "http://127.0.0.1:8123/";
    }
    ++ lib.optional config.services.syncthing.enable {
      service = "syncthing";
      url = "http://${config.services.syncthing.guiAddress}/";
    };

  job = name: targets: {
    job_name = name;
    static_configs = [{inherit targets;}];
  };

  # Exporters enabled here or by other modules (nixarr turns on exportarr/wireguard).
  exporterJobs = lib.concatMap (n: lib.optional exp.${n}.enable (job n [(local exp.${n}.port)])) [
    "node"
    "zfs"
    "smartctl"
    "postgres"
    "nginx"
    "exportarr-sonarr"
    "exportarr-radarr"
    "exportarr-prowlarr"
    "wireguard"
  ];

  dashboards = pkgs.linkFarm "morpheus-dashboards" (lib.mapAttrsToList (name: d: {
    name = "${name}.json";
    path = pkgs.writeText "${name}.json" (builtins.toJSON d);
  }) (import ./dashboards.nix {inherit lib;}));
in {
  services = {
    prometheus = {
      enable = true;
      listenAddress = "127.0.0.1";
      retentionTime = "180d";
      globalConfig = {
        scrape_interval = "30s";
        evaluation_interval = "30s";
      };

      exporters = {
        node = {
          enable = true;
          listenAddress = "127.0.0.1";
          # Forced: nixarr also adds "systemd", and node_exporter rejects repeated flags.
          enabledCollectors = lib.mkForce ["systemd" "drm" "processes"];
        };
        zfs = {
          enable = lib.mkDefault config.boot.zfs.enabled;
          listenAddress = "127.0.0.1";
        };
        smartctl = {
          enable = true;
          listenAddress = "127.0.0.1";
        };
        postgres = {
          inherit (config.services.postgresql) enable;
          listenAddress = "127.0.0.1";
          runAsLocalSuperUser = true;
        };
        nginx = {
          inherit (config.services.nginx) enable;
          listenAddress = "127.0.0.1";
        };
        blackbox = {
          enable = true;
          listenAddress = "127.0.0.1";
          configFile = (pkgs.formats.yaml {}).generate "blackbox.yml" {
            modules.http_2xx = {
              prober = "http";
              timeout = "10s";
            };
          };
        };
      };

      scrapeConfigs =
        exporterJobs
        ++ [
          (job "prometheus" [(local config.services.prometheus.port)])
          {
            job_name = "blackbox";
            metrics_path = "/probe";
            params.module = ["http_2xx"];
            static_configs =
              map (p: {
                targets = [p.url];
                labels.service = p.service;
              })
              probes;
            relabel_configs = [
              {
                source_labels = ["__address__"];
                target_label = "__param_target";
              }
              {
                source_labels = ["__param_target"];
                target_label = "instance";
              }
              {
                target_label = "__address__";
                replacement = local exp.blackbox.port;
              }
            ];
          }
        ]
        ++ lib.optional config.services.immich.enable
        (job "immich" (map (p: "localhost:${toString p}") (lib.attrValues immichMetricsPorts)))
        ++ lib.optional config.services.hydra.enable (
          let
            inherit (config.services.hydra.queueRunner) rest;
          in
            job "hydra" ["${rest.address}:${toString rest.port}"]
        )
        ++ lib.optional config.services.vikunja.enable (
          job "vikunja" [(local config.services.vikunja.port)]
          // {metrics_path = "/api/v1/metrics";}
        );
    };

    immich.environment = lib.mkIf config.services.immich.enable {
      IMMICH_TELEMETRY_INCLUDE = "all";
      IMMICH_API_METRICS_PORT = toString immichMetricsPorts.api;
      IMMICH_MICROSERVICES_METRICS_PORT = toString immichMetricsPorts.microservices;
    };

    vikunja.settings.metrics.enabled = lib.mkIf config.services.vikunja.enable true;

    nginx = {
      statusPage = true;
      # Vikunja's metrics route has no auth; keep it off the proxied vhost.
      virtualHosts = lib.mkIf config.services.vikunja.enable {
        "tasks.${domain}".locations."= /api/v1/metrics".return = "404";
      };
    };

    grafana = {
      enable = true;
      settings = {
        server = {
          http_addr = "127.0.0.1";
          # 3000 is Hydra.
          http_port = 3001;
          inherit domain;
          root_url = "https://grafana.${domain}/";
        };
        # Generated on first start (see preStart) so it never lands in the store.
        security.secret_key = "$__file{${config.services.grafana.dataDir}/secret_key}";
        analytics.reporting_enabled = false;
        dashboards.default_home_dashboard_path = "${dashboards}/home.json";
      };

      provision = {
        enable = true;
        datasources.settings = {
          apiVersion = 1;
          datasources = [
            {
              name = "Prometheus";
              type = "prometheus";
              uid = "prometheus";
              url = "http://${local config.services.prometheus.port}";
              isDefault = true;
              jsonData.timeInterval = config.services.prometheus.globalConfig.scrape_interval;
            }
          ];
        };
        dashboards.settings = {
          apiVersion = 1;
          providers = [
            {
              name = "nix";
              folder = "Morpheus";
              disableDeletion = true;
              options.path = dashboards;
            }
          ];
        };
      };
    };

    localProxy.subDomains.grafana = {
      port = config.services.grafana.settings.server.http_port;
      extraConfig.proxyWebsockets = true;
    };
  };

  systemd.services.grafana.preStart = ''
    key=${config.services.grafana.dataDir}/secret_key
    if [ ! -s "$key" ]; then
      (umask 077; head -c 32 /dev/urandom | base64 -w0 > "$key")
    fi
  '';
}
