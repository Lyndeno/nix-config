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

  # Found by port, so renaming Vikunja's subdomain cannot silently re-expose its metrics route.
  vikunjaProxy = lib.findFirst (v: v.port == config.services.vikunja.port) null (lib.attrValues config.services.localProxy.subDomains);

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
    "nginxlog"
    "exportarr-sonarr"
    "exportarr-radarr"
    "exportarr-prowlarr"
    "wireguard"
  ];

  # Read by node_exporter's textfile collector; jobs below drop *.prom files here.
  textfileDir = "/run/prometheus-textfile";

  # No Transmission exporter is packaged; poll its RPC (session-id handshake) into a textfile.
  transmissionScript = pkgs.writeShellApplication {
    name = "transmission-metrics";
    runtimeInputs = [pkgs.curl pkgs.jq];
    text = ''
      out=${textfileDir}/transmission.prom
      # On failure keep only a 0 marker: stale values drop out, but the dashboards can still flag the job.
      trap 'echo "textfile_job_success{name=\"transmission\"} 0" > "$out"; rm -f "$out.tmp"' ERR
      url=http://127.0.0.1:${toString config.services.transmission.settings.rpc-port}/transmission/rpc
      sid=$(curl -sS -o /dev/null -D - "$url" | sed -n 's/^x-transmission-session-id: *\([^[:space:]]*\).*/\1/Ip')
      rpc() { curl -sS --fail -H "X-Transmission-Session-Id: $sid" -d "$1" "$url"; }
      stats=$(rpc '{"method":"session-stats"}')
      torrents=$(rpc '{"method":"torrent-get","arguments":{"fields":["status","error"]}}')
      jq -rn --argjson s "$stats" --argjson t "$torrents" '
        $s.arguments as $a | $t.arguments.torrents as $ts |
        "transmission_download_speed_bytes \($a.downloadSpeed)",
        "transmission_upload_speed_bytes \($a.uploadSpeed)",
        "transmission_torrents \($a.torrentCount)",
        "transmission_torrents_active \($a.activeTorrentCount)",
        "transmission_torrents_errored \([$ts[] | select(.error != 0)] | length)",
        "transmission_downloaded_bytes_total \($a["cumulative-stats"].downloadedBytes)",
        "transmission_uploaded_bytes_total \($a["cumulative-stats"].uploadedBytes)",
        ({stopped: 0, check_wait: 1, checking: 2, download_wait: 3, downloading: 4, seed_wait: 5, seeding: 6}
          | to_entries[] | .value as $v
          | "transmission_torrents_by_status{status=\"\(.key)\"} \([$ts[] | select(.status == $v)] | length)")
      ' > "$out.tmp"
      echo 'textfile_job_success{name="transmission"} 1' >> "$out.tmp"
      mv "$out.tmp" "$out"
    '';
  };

  # zfs_exporter only reports pool totals; export per-disk state, error counts and scrub/resilver progress.
  zpoolScript = pkgs.writeShellApplication {
    name = "zpool-metrics";
    runtimeInputs = [config.boot.zfs.package pkgs.jq pkgs.coreutils pkgs.gnused];
    text = ''
      out=${textfileDir}/zpool.prom
      trap 'echo "textfile_job_success{name=\"zpool\"} 0" > "$out"; rm -f "$out.tmp"' ERR
      status=$(zpool status -j -p --json-int)
      {
        jq -r '.pools[] | .name as $p | .scan_stats // empty | . as $s |
          "zpool_scan_active{pool=\"\($p)\",function=\"\($s.function | ascii_downcase)\"} \(if $s.state == "SCANNING" then 1 else 0 end)",
          "zpool_scan_progress_ratio{pool=\"\($p)\"} \(if $s.to_examine > $s.skipped then $s.issued / ($s.to_examine - $s.skipped) else 0 end)",
          "zpool_scan_errors{pool=\"\($p)\"} \($s.errors)"' <<<"$status"
        # Spares are skipped: an in-use spare already appears under vdevs.
        jq -r '.pools[] | .name as $p |
          ((.vdevs // {}) | [.. | objects | select(.vdev_type == "disk") | . + {role: "data"}]),
          ((.l2cache // {}) | [.. | objects | select(.vdev_type == "disk") | . + {role: "cache"}])
          | .[] | [$p, .name, .role, .state, .path, .read_errors, .write_errors, .checksum_errors] | @tsv' <<<"$status" |
          while IFS=$'\t' read -r pool vdev role state path r w c; do
            # Match smartctl_exporter's device label: sdX, or the nvmeX controller.
            dev=$(basename "$(readlink -f "$path")" | sed -E 's/^(nvme[0-9]+)n.*/\1/; s/^(sd[a-z]+)[0-9]*$/\1/')
            l="pool=\"$pool\",vdev=\"$vdev\",device=\"$dev\",role=\"$role\""
            case $state in
              ONLINE) s=0 ;; DEGRADED) s=1 ;; FAULTED) s=2 ;; OFFLINE) s=3 ;; UNAVAIL) s=4 ;; REMOVED) s=5 ;; *) s=6 ;;
            esac
            echo "zpool_vdev_state{$l} $s"
            echo "zpool_vdev_errors{$l,type=\"read\"} $r"
            echo "zpool_vdev_errors{$l,type=\"write\"} $w"
            echo "zpool_vdev_errors{$l,type=\"checksum\"} $c"
          done
        echo 'textfile_job_success{name="zpool"} 1'
      } > "$out.tmp"
      mv "$out.tmp" "$out"
    '';
  };

  # The borgmatic exporter locks the repo on every scrape; read stats once after each successful backup instead.
  borgScript = pkgs.writeShellApplication {
    name = "borg-metrics";
    runtimeInputs = [pkgs.borgmatic pkgs.jq];
    text = ''
      out=${textfileDir}/borg.prom
      info=$(borgmatic info --json --archive latest)
      list=$(borgmatic repo-list --json)
      jq -rn --argjson i "$info" --argjson l "$list" '
        $i[0] as $r | $r.cache.stats as $c | $r.archives[0] as $a |
        "borg_repo_original_bytes \($c.total_size)",
        "borg_repo_compressed_bytes \($c.total_csize)",
        "borg_repo_stored_bytes \($c.unique_csize)",
        "borg_repo_archives \($l[0].archives | length)",
        "borg_last_archive_original_bytes \($a.stats.original_size)",
        "borg_last_archive_compressed_bytes \($a.stats.compressed_size)",
        "borg_last_archive_added_bytes \($a.stats.deduplicated_size)",
        "borg_last_archive_files \($a.stats.nfiles)",
        "borg_last_archive_duration_seconds \($a.duration)"
      ' > "$out.tmp"
      mv "$out.tmp" "$out"
    '';
  };

  # node_exporter has no zram collector; mm_stat holds stored, compressed and RAM-used bytes.
  zramScript = pkgs.writeShellApplication {
    name = "zram-metrics";
    text = ''
      out=${textfileDir}/zram.prom
      for d in /sys/block/zram*; do
        [ -r "$d/mm_stat" ] || continue
        read -r orig compr used _ max _ < "$d/mm_stat"
        l="device=\"''${d##*/}\""
        echo "zram_original_bytes{$l} $orig"
        echo "zram_compressed_bytes{$l} $compr"
        echo "zram_memory_used_bytes{$l} $used"
        echo "zram_memory_used_max_bytes{$l} $max"
      done > "$out.tmp"
      mv "$out.tmp" "$out"
    '';
  };

  nginxlogSyslogPort = 5531;

  dashboards = pkgs.linkFarm "morpheus-dashboards" (lib.mapAttrsToList (name: d: {
    name = "${name}.json";
    path = pkgs.writeText "${name}.json" (builtins.toJSON d);
  }) (import ./dashboards {inherit lib;}));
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
          extraFlags = ["--collector.textfile.directory=${textfileDir}"];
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
        nginxlog = {
          inherit (config.services.nginx) enable;
          listenAddress = "127.0.0.1";
          settings.namespaces = [
            {
              name = "nginxlog";
              format = ''$server_name "$request" $status $body_bytes_sent $request_time'';
              source.syslog = {
                listen_address = "udp://127.0.0.1:${toString nginxlogSyslogPort}";
                format = "rfc3164";
                tags = ["nginx"];
              };
              relabel_configs = [
                {
                  target_label = "site";
                  from = "server_name";
                }
              ];
              histogram_buckets = [0.005 0.01 0.025 0.05 0.1 0.25 0.5 1 2.5 5 10];
            }
          ];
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
        (job "immich" (map local (lib.attrValues immichMetricsPorts)))
        ++ lib.optional config.services.hydra.enable (
          let
            inherit (config.services.hydra.queueRunner) rest;
          in
            job "hydra" ["${rest.address}:${toString rest.port}"]
        )
        ++ lib.optional config.services.vikunja.enable (
          job "vikunja" [(local config.services.vikunja.port)]
          // {metrics_path = "/api/v1/metrics";}
        )
        # tailscaled serves its client metrics on the Tailscale service IP.
        ++ lib.optional config.services.tailscale.enable (job "tailscale" ["100.100.100.100"]);
    };

    immich.environment = lib.mkIf config.services.immich.enable {
      IMMICH_TELEMETRY_INCLUDE = "all";
      IMMICH_API_METRICS_PORT = toString immichMetricsPorts.api;
      IMMICH_MICROSERVICES_METRICS_PORT = toString immichMetricsPorts.microservices;
    };

    vikunja.settings.metrics.enabled = lib.mkIf config.services.vikunja.enable true;

    nginx = {
      statusPage = true;
      # Feed per-site traffic to nginxlog; setting access_log here replaces nginx's default, so keep the file log too.
      commonHttpConfig = ''
        log_format nginxlog '$server_name "$request" $status $body_bytes_sent $request_time';
        access_log syslog:server=127.0.0.1:${toString nginxlogSyslogPort},tag=nginx,nohostname nginxlog;
        access_log /var/log/nginx/access.log;
      '';
      # Vikunja's metrics route has no auth; keep it off the proxied vhost.
      virtualHosts = lib.mkIf (config.services.vikunja.enable && vikunjaProxy != null) {
        "${vikunjaProxy.subDomain}.${domain}".locations."= /api/v1/metrics".return = "404";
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
        "auth.generic_oauth" = let
          inherit (config.services.sso.apps.grafana) endpoints;
        in {
          enabled = true;
          name = "Kanidm";
          client_id = "grafana";
          client_secret = "$__file{${config.age.secrets.kanidm-grafana.path}}";
          use_pkce = true;
          scopes = "openid profile email";
          auth_url = endpoints.authorize;
          token_url = endpoints.token;
          api_url = endpoints.userinfo;
          login_attribute_path = "preferred_username";
          allow_assign_grafana_admin = true;
          role_attribute_path = "contains(grafana_role[*], 'GrafanaAdmin') && 'GrafanaAdmin' || 'Viewer'";
        };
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

    sso.apps.grafana = {
      displayName = "Grafana";
      icon = "${config.services.grafana.package}/share/grafana/public/img/grafana_icon.svg";
      callbacks = ["/login/generic_oauth"];
      landing = "/login/generic_oauth";
      adminRole = {
        claim = "grafana_role";
        value = "GrafanaAdmin";
      };
    };

    localProxy.subDomains.grafana = {
      port = config.services.grafana.settings.server.http_port;
      extraConfig.proxyWebsockets = true;
    };

    # RAPL energy counters are root-only; let node_exporter's rapl collector read them for CPU power.
    udev.extraRules = ''
      ACTION=="add", SUBSYSTEM=="powercap", TEST=="energy_uj", RUN+="${pkgs.coreutils}/bin/chgrp ${exp.node.group} /sys%p/energy_uj", RUN+="${pkgs.coreutils}/bin/chmod g+r /sys%p/energy_uj"
    '';
  };

  users.groups.prometheus-textfile = {};

  systemd = {
    tmpfiles.rules = ["d ${textfileDir} 0775 root prometheus-textfile - -"];

    services = {
      grafana.preStart = ''
        key=${config.services.grafana.dataDir}/secret_key
        if [ ! -s "$key" ]; then
          (umask 077; head -c 32 /dev/urandom | base64 -w0 > "$key")
        fi
      '';

      transmission-metrics = lib.mkIf config.services.transmission.enable {
        description = "Export Transmission stats for Prometheus";
        after = ["transmission.service"];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe transmissionScript;
          DynamicUser = true;
          SupplementaryGroups = ["prometheus-textfile"];
          ReadWritePaths = [textfileDir];
          UMask = "0022";
          ProtectSystem = "strict";
          ProtectHome = true;
          PrivateTmp = true;
          PrivateDevices = true;
          RestrictAddressFamilies = ["AF_INET" "AF_INET6"];
          NoNewPrivileges = true;
          CapabilityBoundingSet = "";
        };
      };

      zpool-metrics = lib.mkIf config.boot.zfs.enabled {
        description = "Export per-disk ZFS state and errors for Prometheus";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe zpoolScript;
          DynamicUser = true;
          SupplementaryGroups = ["prometheus-textfile"];
          ReadWritePaths = [textfileDir];
          UMask = "0022";
          ProtectSystem = "strict";
          ProtectHome = true;
          PrivateTmp = true;
          # Needs /dev/zfs and the /dev/disk/by-id links, so no PrivateDevices.
          DevicePolicy = "closed";
          DeviceAllow = ["/dev/zfs rw"];
          RestrictAddressFamilies = ["AF_UNIX"];
          NoNewPrivileges = true;
          CapabilityBoundingSet = "";
        };
      };

      zram-metrics = lib.mkIf config.zramSwap.enable {
        description = "Export zram usage for Prometheus";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe zramScript;
          DynamicUser = true;
          SupplementaryGroups = ["prometheus-textfile"];
          ReadWritePaths = [textfileDir];
          UMask = "0022";
          ProtectSystem = "strict";
          ProtectHome = true;
          PrivateTmp = true;
          PrivateDevices = true;
          RestrictAddressFamilies = "none";
          NoNewPrivileges = true;
          CapabilityBoundingSet = "";
        };
      };

      borgmatic.onSuccess = lib.mkIf config.services.borgmatic.enable ["borg-metrics.service"];
      borg-metrics = lib.mkIf config.services.borgmatic.enable {
        description = "Export borg repository and last-archive stats for Prometheus";
        # Root, like borgmatic itself: it needs the repo passphrase and SSH key.
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe borgScript;
          UMask = "0022";
        };
      };
    };

    timers = {
      transmission-metrics = lib.mkIf config.services.transmission.enable {
        wantedBy = ["timers.target"];
        timerConfig = {
          OnBootSec = "1min";
          OnUnitActiveSec = "30s";
          AccuracySec = "5s";
        };
      };

      zpool-metrics = lib.mkIf config.boot.zfs.enabled {
        wantedBy = ["timers.target"];
        timerConfig = {
          OnBootSec = "1min";
          OnUnitActiveSec = "1min";
          AccuracySec = "5s";
        };
      };

      zram-metrics = lib.mkIf config.zramSwap.enable {
        wantedBy = ["timers.target"];
        timerConfig = {
          OnBootSec = "1min";
          OnUnitActiveSec = "30s";
          AccuracySec = "5s";
        };
      };
    };
  };
}
