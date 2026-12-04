{
  linkTo,
  q,
  vmap,
  stat,
  tile,
  gauge,
  ts,
  mkDashboard,
  cpuTemp,
  cpuBusy,
  memUsed,
  disksAtRisk,
  serviceStatus,
  networkGraph,
  ...
}:
mkDashboard {
  name = "home";
  title = "Morpheus";
  sections = [
    {
      title = "Health";
      lines = [
        [
          (tile {
            title = "Services down";
            w = 4;
            thresholds = [["green" null] ["red" 1]];
            links = linkTo "services";
            expr = "count(probe_success == 0) or vector(0)";
          })
          (tile {
            title = "Failed units";
            w = 4;
            thresholds = [["green" null] ["red" 1]];
            links = linkTo "jobs";
            expr = ''count(node_systemd_unit_state{state="failed"} == 1) or vector(0)'';
          })
          (tile {
            title = "Pools";
            description = "Worst health across all ZFS pools.";
            w = 4;
            links = linkTo "storage";
            mappings = vmap {
              "0" = ["ONLINE" "green"];
              "1" = ["DEGRADED" "orange"];
              "2" = ["FAULTED" "red"];
              "3" = ["OFFLINE" "red"];
              "4" = ["UNAVAIL" "red"];
              "5" = ["REMOVED" "red"];
              "6" = ["SUSPENDED" "red"];
            };
            expr = "max(zfs_pool_health)";
          })
          (tile {
            title = "Disks at risk";
            description = "Disks with pending sectors, reallocations in the last 7 days, NVMe media errors, a failed SMART status, or a ZFS state other than ONLINE.";
            w = 4;
            thresholds = [["green" null] ["red" 1]];
            links = linkTo "storage";
            expr = disksAtRisk;
          })
          (tile {
            title = "Last backup";
            description = "Time since the borgmatic timer last fired; a failed run shows under Failed units.";
            w = 4;
            unit = "dtdurations";
            thresholds = [["green" null] ["orange" 7200] ["red" 21600]];
            links = linkTo "jobs";
            expr = ''time() - node_systemd_timer_last_trigger_seconds{name="borgmatic.timer"}'';
          })
          (tile {
            title = "TLS expires in";
            w = 4;
            unit = "dtdurations";
            thresholds = [["red" null] ["orange" 604800] ["green" 1814400]];
            links = linkTo "services";
            expr = "min(probe_ssl_earliest_cert_expiry) - time()";
          })
        ]
        [serviceStatus]
      ];
    }
    {
      title = "System";
      lines = [
        [
          (gauge {
            title = "CPU";
            w = 4;
            thresholds = [["green" null] ["orange" 70] ["red" 90]];
            links = linkTo "system";
            expr = cpuBusy;
          })
          (gauge {
            title = "Memory";
            description = "Used by processes, excluding the reclaimable ZFS ARC.";
            w = 4;
            thresholds = [["green" null] ["orange" 75] ["red" 90]];
            links = linkTo "system";
            expr = memUsed;
          })
          (gauge {
            title = "GPU";
            w = 4;
            thresholds = [["green" null] ["orange" 70] ["red" 90]];
            links = linkTo "system";
            expr = "max(node_drm_gpu_busy_percent)";
          })
          (gauge {
            title = "VRAM";
            w = 4;
            thresholds = [["green" null] ["orange" 80] ["red" 95]];
            links = linkTo "system";
            expr = "100 * max(node_drm_memory_vram_used_bytes / node_drm_memory_vram_size_bytes)";
          })
          (stat {
            title = "CPU temp";
            w = 4;
            unit = "celsius";
            decimals = 0;
            thresholds = [["green" null] ["orange" 75] ["red" 85]];
            links = linkTo "system";
            expr = cpuTemp;
          })
          (gauge {
            title = "Fullest pool";
            w = 4;
            thresholds = [["green" null] ["orange" 80] ["red" 90]];
            links = linkTo "storage";
            expr = "100 * max(zfs_pool_allocated_bytes / zfs_pool_size_bytes)";
          })
        ]
        [
          (ts {
            title = "CPU and memory";
            w = 12;
            unit = "percent";
            min = 0;
            max = 100;
            targets = [(q cpuBusy "CPU") (q memUsed "Memory")];
          })
          (networkGraph {})
        ]
      ];
    }
  ];
}
