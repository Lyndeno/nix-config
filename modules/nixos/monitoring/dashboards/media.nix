{
  q,
  qi,
  negY,
  stat,
  bar,
  ts,
  rate,
  vmap,
  mkDashboard,
  collectorOk,
  number,
  ...
}:
mkDashboard {
  name = "media";
  title = "Morpheus / Media";
  from = "now-24h";
  sections = [
    {
      title = "Library";
      lines = [
        [
          (stat {
            title = "Series";
            w = 4;
            colorMode = "none";
            expr = "sonarr_series_total";
          })
          (stat {
            title = "Episodes on disk";
            w = 4;
            colorMode = "none";
            expr = "sonarr_episode_downloaded_total";
          })
          (number {
            title = "Episodes missing";
            w = 4;
            thresholds = [["green" null] ["orange" 1]];
            expr = "sonarr_episode_missing_total";
          })
          (stat {
            title = "Movies";
            w = 4;
            colorMode = "none";
            expr = "radarr_movie_total";
          })
          (number {
            title = "Movies missing";
            w = 4;
            thresholds = [["green" null] ["orange" 1]];
            expr = "radarr_movie_missing_total";
          })
          (stat {
            title = "Download queue";
            w = 4;
            colorMode = "none";
            # Each exporter drops its queue metric while that queue is empty.
            expr = ''sum({__name__=~"(sonarr|radarr)_queue_total"}) or vector(0)'';
          })
        ]
        [
          (bar {
            title = "Media on disk";
            w = 24;
            h = 6;
            unit = "bytes";
            color = {mode = "continuous-BlPu";};
            targets = [(qi ''sort_desc(zfs_dataset_used_bytes{type="filesystem", name=~".+/media/.+"})'' "{{name}}")];
          })
        ]
      ];
    }
    {
      title = "Downloads (Transmission)";
      lines = [
        [
          (stat {
            title = "Active torrents";
            w = 4;
            colorMode = "none";
            expr = "transmission_torrents_active";
          })
          (stat {
            title = "Downloading";
            w = 4;
            colorMode = "none";
            expr = ''transmission_torrents_by_status{status="downloading"}'';
          })
          (stat {
            title = "Seeding";
            w = 4;
            colorMode = "none";
            expr = ''transmission_torrents_by_status{status="seeding"}'';
          })
          (number {
            title = "Errored";
            w = 4;
            thresholds = [["green" null] ["orange" 1]];
            expr = "transmission_torrents_errored";
          })
          (number {
            title = "Ratio (all-time)";
            w = 4;
            decimals = 2;
            thresholds = [["orange" null] ["green" 1]];
            noValue = "—";
            expr = "transmission_uploaded_bytes_total / (transmission_downloaded_bytes_total > 0)";
          })
          (number {
            title = "Collector";
            description = "transmission-metrics polls every 30 s; FAILING means its last run errored or it has not written for 2 minutes.";
            w = 4;
            colorMode = "background";
            mappings = vmap {
              "0" = ["FAILING" "red"];
              "1" = ["OK" "green"];
            };
            expr = collectorOk "transmission" 120;
          })
        ]
        [
          (ts {
            title = "Transfer rate";
            w = 16;
            unit = "Bps";
            overrides = [(negY "Upload")];
            targets = [
              (q "transmission_download_speed_bytes" "Download")
              (q "transmission_upload_speed_bytes" "Upload")
            ];
          })
          (number {
            title = "Transferred (all-time)";
            w = 8;
            h = 8;
            unit = "bytes";
            colorMode = "none";
            textMode = "value_and_name";
            targets = [
              (q "transmission_downloaded_bytes_total" "Downloaded")
              (q "transmission_uploaded_bytes_total" "Uploaded")
            ];
          })
        ]
      ];
    }
    {
      title = "Indexers & VPN";
      lines = [
        [
          (ts {
            title = "Indexer activity";
            w = 9;
            unit = "short";
            custom.drawStyle = "bars";
            targets = [
              (q "sum(increase(prowlarr_indexer_queries_total[1h]))" "Queries / h")
              (q "sum(increase(prowlarr_indexer_grabs_total[1h]))" "Grabs / h")
            ];
          })
          (ts {
            title = "VPN traffic";
            w = 9;
            unit = "bps";
            overrides = [(negY "Sent")];
            targets = [
              (q "8 * sum(${rate "wireguard_received_bytes_total"})" "Received")
              (q "8 * sum(${rate "wireguard_sent_bytes_total"})" "Sent")
            ];
          })
          (number {
            title = "VPN handshake age";
            description = "WireGuard re-handshakes every ~2 minutes while traffic flows.";
            w = 6;
            h = 8;
            unit = "s";
            thresholds = [["green" null] ["orange" 180] ["red" 300]];
            expr = "time() - max(wireguard_latest_handshake_seconds)";
          })
        ]
      ];
    }
  ];
}
