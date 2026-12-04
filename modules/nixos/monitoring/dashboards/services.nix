{
  q,
  qi,
  fixedColor,
  stat,
  bar,
  ts,
  rate,
  keepName,
  mkDashboard,
  siteFilter,
  siteRate,
  serviceStatus,
  number,
  ...
}:
mkDashboard {
  name = "services";
  title = "Morpheus / Services";
  sections = [
    {
      title = "Availability";
      lines = [
        [(serviceStatus {links = [];})]
        [
          (ts {
            title = "Response time";
            w = 16;
            unit = "s";
            custom.fillOpacity = 0;
            targets = [(q "probe_duration_seconds" "{{service}}")];
          })
          (number {
            title = "TLS certificate expires in";
            w = 8;
            h = 8;
            unit = "dtdurations";
            thresholds = [["red" null] ["orange" 604800] ["green" 1814400]];
            expr = "min(probe_ssl_earliest_cert_expiry) - time()";
          })
        ]
      ];
    }
    {
      title = "Databases & web";
      lines = [
        [
          (bar {
            title = "Database size";
            w = 8;
            unit = "bytes";
            color = {mode = "continuous-BlPu";};
            targets = [(qi ''sort_desc(pg_database_size_bytes{datname!~"template.*"})'' "{{datname}}")];
          })
          (ts {
            title = "Postgres connections";
            w = 8;
            stack = true;
            targets = [(q ''sum by (datname) (pg_stat_activity_count{datname!=""})'' "{{datname}}")];
          })
          (ts {
            title = "Postgres transactions";
            w = 8;
            unit = "ops";
            targets = [(q ''sum by (datname) (${rate ''pg_stat_database_xact_commit{datname!~"template.*"}''})'' "{{datname}}")];
          })
        ]
        [
          (ts {
            title = "nginx requests";
            w = 12;
            h = 7;
            unit = "reqps";
            targets = [(q (rate "nginx_http_requests_total") "Requests")];
          })
          (ts {
            title = "nginx connections";
            w = 12;
            h = 7;
            stack = true;
            targets = [
              (q "nginx_connections_reading" "Reading")
              (q "nginx_connections_writing" "Writing")
              (q "nginx_connections_waiting" "Idle keep-alive")
            ];
          })
        ]
      ];
    }
    {
      title = "Traffic by site";
      lines = [
        [
          (ts {
            title = "Requests";
            description = "Includes the blackbox probe that hits each site every 30 s.";
            w = 12;
            unit = "reqps";
            stack = true;
            targets = [(q (siteRate "response_count_total" "") "{{site}}")];
          })
          (ts {
            title = "Bandwidth out";
            w = 12;
            unit = "Bps";
            stack = true;
            targets = [(q (siteRate "response_size_bytes" "") "{{site}}")];
          })
        ]
        [
          (ts {
            title = "Server errors (5xx)";
            w = 12;
            unit = "reqps";
            custom.fillOpacity = 0;
            targets = [(q "${siteRate "response_count_total" '', status=~"5.."''} > 0" "{{site}}")];
          })
          (ts {
            title = "Response time (p95)";
            w = 12;
            unit = "s";
            custom.fillOpacity = 0;
            targets = [(q "histogram_quantile(0.95, sum by (le, site) (${rate ''nginxlog_http_response_time_seconds_hist_bucket{${siteFilter}}''}))" "{{site}}")];
          })
        ]
      ];
    }
    {
      title = "Photos & tasks";
      lines = [
        [
          (number {
            title = "Immich users";
            w = 4;
            colorMode = "none";
            expr = "max(immich_users_total)";
          })
          (number {
            title = "Immich jobs failed (24h)";
            w = 4;
            thresholds = [["green" null] ["orange" 1]];
            expr = ''sum(increase(${keepName ''{__name__=~"immich_jobs_.+_failed(_total)?"}''}[24h:5m])) or vector(0)'';
          })
          (stat {
            title = "Tasks";
            w = 4;
            colorMode = "none";
            expr = "vikunja_task_count";
          })
          (number {
            title = "Projects";
            w = 4;
            colorMode = "none";
            expr = "vikunja_project_count";
          })
          (number {
            title = "Attachments";
            w = 4;
            colorMode = "none";
            expr = "vikunja_attachments_count";
          })
          (number {
            title = "Vikunja users";
            w = 4;
            colorMode = "none";
            expr = "vikunja_user_count";
          })
        ]
        [
          (ts {
            title = "Immich active jobs";
            w = 12;
            stack = true;
            targets = [(q ''sum by (queue) (label_replace({__name__=~"immich_queues_.+_active"}, "queue", "$1", "__name__", "immich_queues_(.+)_active"))'' "{{queue}}")];
          })
          (ts {
            title = "Immich jobs processed";
            w = 12;
            unit = "ops";
            overrides = [(fixedColor "Failed" "red")];
            targets = [
              (q ''sum(rate(${keepName ''{__name__=~"immich_jobs_.+_success(_total)?"}''}[$__rate_interval:]))'' "Succeeded")
              (q ''sum(rate(${keepName ''{__name__=~"immich_jobs_.+_failed(_total)?"}''}[$__rate_interval:])) or vector(0)'' "Failed")
            ];
          })
        ]
      ];
    }
  ];
}
