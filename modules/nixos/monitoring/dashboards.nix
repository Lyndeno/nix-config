# Grafana dashboards for morpheus: a short home dashboard whose tiles link to
# five detailed ones. Sections are lists of lines; each line's panel widths sum
# to 24 and the layout function assigns grid positions, so Grafana stacks them
# in reading order on phones.
{lib}: let
  ds = {
    type = "prometheus";
    uid = "prometheus";
  };

  uids = {
    home = "morpheus";
    system = "morpheus-system";
    storage = "morpheus-storage";
    services = "morpheus-services";
    media = "morpheus-media";
    jobs = "morpheus-jobs";
  };

  # Keeps the time range when jumping from a tile to its dashboard.
  linkTo = dash: [
    {
      title = "Open ${dash} dashboard";
      url = "/d/${uids.${dash}}?\${__url_time_range}";
    }
  ];

  q = expr: legend: {inherit expr legend;};
  qi = expr: legend: {
    inherit expr legend;
    instant = true;
  };
  # One column of a table panel; the merge transformation joins columns on their labels.
  qt = expr: {
    inherit expr;
    legend = "";
    instant = true;
    format = "table";
  };

  mkTargets = lib.imap0 (i: t: {
    datasource = ds;
    refId = lib.elemAt (lib.stringToCharacters "ABCDEFGHIJKL") i;
    inherit (t) expr;
    legendFormat = t.legend;
    instant = t.instant or false;
    range = !(t.instant or false);
    format = t.format or "time_series";
  });

  steps = list: {
    mode = "absolute";
    steps =
      map (s: {
        color = lib.elemAt s 0;
        value = lib.elemAt s 1;
      })
      list;
  };

  vmap = pairs: [
    {
      type = "value";
      options =
        lib.mapAttrs (_: v: {
          text = lib.elemAt v 0;
          color = lib.elemAt v 1;
        })
        pairs;
    }
  ];

  reduce = {
    calcs = ["lastNotNull"];
    fields = "";
    values = false;
  };

  negY = regex: {
    matcher = {
      id = "byRegexp";
      options = regex;
    };
    properties = [
      {
        id = "custom.transform";
        value = "negative-Y";
      }
    ];
  };

  rightAxis = name: unit: {
    matcher = {
      id = "byName";
      options = name;
    };
    properties = [
      {
        id = "unit";
        value = unit;
      }
      {
        id = "custom.axisPlacement";
        value = "right";
      }
    ];
  };

  fixedColor = name: color: {
    matcher = {
      id = "byName";
      options = name;
    };
    properties = [
      {
        id = "color";
        value = {
          mode = "fixed";
          fixedColor = color;
        };
      }
    ];
  };

  stripUnitSuffix = {
    id = "renameByRegex";
    options = {
      regex = "(.*)\\.(service|timer)";
      renamePattern = "$1";
    };
  };

  panel = {
    type,
    title,
    w,
    h,
    targets,
    options,
    unit ? "none",
    thresholds ? [["green" null]],
    color ? {mode = "thresholds";},
    custom ? {},
    min ? null,
    max ? null,
    decimals ? null,
    mappings ? [],
    noValue ? null,
    links ? [],
    overrides ? [],
    transformations ? [],
    description ? "",
    ...
  }: {
    inherit type title w h options transformations description;
    datasource = ds;
    targets = mkTargets targets;
    fieldConfig = {
      defaults = lib.filterAttrs (_: v: v != null) {
        inherit unit color custom min max decimals mappings noValue links;
        thresholds = steps thresholds;
      };
      inherit overrides;
    };
  };

  stat = args:
    panel ({h = 5;}
      // args
      // {
        type = "stat";
        options = {
          colorMode = args.colorMode or "value";
          graphMode = args.graphMode or "area";
          textMode = args.textMode or "auto";
          justifyMode = "auto";
          orientation = "auto";
          wideLayout = true;
          showPercentChange = false;
          reduceOptions = reduce;
        };
      });

  # A red/green tile for the home dashboard's health row.
  tile = args:
    stat ({
        h = 4;
        colorMode = "background";
        graphMode = "none";
      }
      // args);

  gauge = args:
    panel ({
        h = 5;
        unit = "percent";
        min = 0;
        max = 100;
      }
      // args
      // {
        type = "gauge";
        options = {
          reduceOptions = reduce;
          showThresholdMarkers = true;
          showThresholdLabels = false;
          sizing = "auto";
          minVizWidth = 75;
          minVizHeight = 75;
        };
      });

  bar = args:
    panel ({h = 8;}
      // args
      // {
        type = "bargauge";
        options = {
          displayMode = "gradient";
          orientation = "horizontal";
          valueMode = "color";
          namePlacement = "auto";
          showUnfilled = true;
          sizing = "auto";
          minVizWidth = 8;
          minVizHeight = 16;
          maxVizHeight = 300;
          reduceOptions = reduce;
        };
      });

  table = args:
    panel ({h = 10;}
      // args
      // {
        type = "table";
        custom = {
          align = "auto";
          cellOptions.type = "auto";
          inspect = false;
        };
        options = {
          showHeader = true;
          cellHeight = "sm";
          footer = {
            show = false;
            reducer = ["sum"];
            fields = "";
          };
          sortBy = args.sortBy or [];
        };
      });

  # Colours one table column by thresholds, transparent below the first step.
  cellColor = name: thresholds: {
    matcher = {
      id = "byName";
      options = name;
    };
    properties = [
      {
        id = "custom.cellOptions";
        value.type = "color-background";
      }
      {
        id = "thresholds";
        value = steps thresholds;
      }
    ];
  };

  ts = args:
    panel ({h = 8;}
      // args
      // {
        type = "timeseries";
        color = {mode = "palette-classic";};
        custom =
          {
            drawStyle = "line";
            lineWidth = 2;
            fillOpacity = 15;
            gradientMode = "opacity";
            showPoints = "never";
            spanNulls = true;
            axisBorderShow = false;
            stacking = {
              mode =
                if args.stack or false
                then "normal"
                else "none";
              group = "A";
            };
          }
          // args.custom or {};
        options = {
          legend = {
            displayMode = "list";
            placement = "bottom";
            showLegend = true;
          };
          tooltip = {
            mode = "multi";
            sort = "desc";
          };
        };
      });

  rate = metric: "rate(${metric}[$__rate_interval])";
  # rate() drops __name__, so regex-selected counters with equal labels collide; keep the name in a label.
  keepName = sel: ''label_replace(${sel}, "metric", "$1", "__name__", "(.+)")'';

  layout = sections: let
    placeLine = acc: line: let
      height = lib.foldl' lib.max 0 (map (p: p.h) line);
      placed =
        (lib.foldl' (s: p: {
            x = s.x + p.w;
            ps =
              s.ps
              ++ [
                (removeAttrs p ["w" "h"]
                  // {
                    gridPos = {
                      inherit (p) w h;
                      inherit (s) x;
                      inherit (acc) y;
                    };
                  })
              ];
          }) {
            x = 0;
            ps = [];
          }
          line)
        .ps;
    in {
      y = acc.y + height;
      ps = acc.ps ++ placed;
    };
    placeSection = acc: sec: let
      row = {
        type = "row";
        inherit (sec) title;
        collapsed = false;
        panels = [];
        gridPos = {
          x = 0;
          inherit (acc) y;
          w = 24;
          h = 1;
        };
      };
      body =
        lib.foldl' placeLine {
          y = acc.y + 1;
          ps = [];
        }
        sec.lines;
    in {
      inherit (body) y;
      ps = acc.ps ++ [row] ++ body.ps;
    };
  in
    lib.imap1 (i: p: p // {id = i;})
    (lib.foldl' placeSection {
        y = 0;
        ps = [];
      }
      sections)
    .ps;

  mkDashboard = {
    name,
    title,
    from ? "now-6h",
    sections,
  }: {
    uid = uids.${name};
    inherit title;
    tags = ["morpheus"];
    # Every dashboard tagged "morpheus" shows up as a link in the header.
    links = [
      {
        type = "dashboards";
        tags = ["morpheus"];
        asDropdown = false;
        keepTime = true;
        includeVars = false;
        title = "Morpheus";
      }
    ];
    timezone = "browser";
    editable = false;
    graphTooltip = 1;
    refresh = "30s";
    time = {
      inherit from;
      to = "now";
    };
    schemaVersion = 39;
    panels = layout sections;
  };

  cpuWatts = "sum(${rate "node_rapl_package_joules_total"})";
  gpuWatts = ''max(${amdgpu "node_hwmon_power_average_watt"})'';
  tsBytes = filter: "sum(${rate "tailscaled_inbound_bytes_total{${filter}}"}) + sum(${rate "tailscaled_outbound_bytes_total{${filter}}"})";
  siteRate = metric: filter: "sum by (site) (${rate "nginxlog_http_${metric}{site!~\"|_|localhost\"${filter}}"})";
  cpuTemp = ''max(node_hwmon_temp_celsius * on(chip, sensor) group_left(label) node_hwmon_sensor_label{label="Tctl"})'';
  hwmonLabelled = labels: ''node_hwmon_temp_celsius * on(chip, sensor) group_left(label) node_hwmon_sensor_label{label=~"${labels}"}'';
  amdgpu = metric: ''${metric} * on(chip) group_left() node_hwmon_chip_names{chip_name="amdgpu"}'';
  physDisks = ''device=~"nvme[0-9]+n[0-9]+|sd[a-z]+"'';
  cpuBusy = ''100 * (1 - avg(${rate ''node_cpu_seconds_total{mode="idle"}''}))'';
  memUsed = "100 * (1 - (node_memory_MemAvailable_bytes + node_zfs_arc_size) / node_memory_MemTotal_bytes)";
  watchedUnits = "borgmatic|immich-stack|nix-gc|zfs-scrub|zpool-trim|acme-renew-.+|attic-watch-store|hydra-.+|nixarr-.+|wg";

  smartRaw = attr: ''max by (device) (smartctl_device_attribute{attribute_name="${attr}", attribute_value_type="raw"})'';
  # NVMe drives have no model family in smartctl's database (the exporter says "unknown"); fall back to the model name.
  driveInfo = ''max by (device, model_family, serial_number) (label_replace(smartctl_device{model_family=~"|unknown"}, "model_family", "$1", "model_name", "(.+)") or smartctl_device{model_family!~"|unknown"})'';
  # SMART's PASS/FAIL only trips once a drive is nearly dead; these catch it while it is degrading.
  disksAtRisk = ''
    count(
      (${smartRaw "Current_Pending_Sector"} > 0)
      or (max by (device) (delta(smartctl_device_attribute{attribute_name="Reallocated_Sector_Ct", attribute_value_type="raw"}[7d])) > 0)
      or (max by (device) (smartctl_device_media_errors) > 0)
      or (max by (device) (smartctl_device_smart_status) == 0)
      or (max by (device) (zpool_vdev_state) > 0)
    ) or vector(0)'';
  vdevState = vmap {
    "0" = ["ONLINE" "green"];
    "1" = ["DEGRADED" "orange"];
    "2" = ["FAULTED" "red"];
    "3" = ["OFFLINE" "red"];
    "4" = ["UNAVAIL" "red"];
    "5" = ["REMOVED" "red"];
    "6" = ["OTHER" "red"];
  };

  # Shared between Home and Services.
  serviceStatus = stat {
    title = "Service status";
    description = "HTTP probe of every proxied service through nginx and TLS, plus a few local-only ones.";
    w = 24;
    h = 6;
    colorMode = "background";
    graphMode = "none";
    textMode = "value_and_name";
    thresholds = [["red" null] ["green" 1]];
    mappings = vmap {
      "0" = ["DOWN" "red"];
      "1" = ["UP" "green"];
    };
    links = linkTo "services";
    targets = [(q "probe_success" "{{service}}")];
  };

  cpuGraph = args:
    ts ({
        title = "CPU";
        w = 12;
        unit = "percentunit";
        stack = true;
        max = 1;
        targets = [(q ''sum by (mode) (${rate ''node_cpu_seconds_total{mode!="idle"}''}) / scalar(count(node_cpu_seconds_total{mode="idle"}))'' "{{mode}}")];
      }
      // args);

  networkGraph = args:
    ts ({
        title = "Network";
        w = 12;
        unit = "bps";
        overrides = [(negY ".*sent")];
        targets = [
          (q "8 * ${rate ''node_network_receive_bytes_total{device=~"en.*|tailscale0|wg-br"}''}" "{{device}} received")
          (q "8 * ${rate ''node_network_transmit_bytes_total{device=~"en.*|tailscale0|wg-br"}''}" "{{device}} sent")
        ];
      }
      // args);

  home = mkDashboard {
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
              targets = [(q "count(probe_success == 0) or vector(0)" "")];
            })
            (tile {
              title = "Failed units";
              w = 4;
              thresholds = [["green" null] ["red" 1]];
              links = linkTo "jobs";
              targets = [(q ''count(node_systemd_unit_state{state="failed"} == 1) or vector(0)'' "")];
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
              targets = [(q "max(zfs_pool_health)" "")];
            })
            (tile {
              title = "Disks at risk";
              description = "Disks with pending sectors, reallocations in the last 7 days, NVMe media errors, a failed SMART status, or a ZFS state other than ONLINE.";
              w = 4;
              thresholds = [["green" null] ["red" 1]];
              links = linkTo "storage";
              targets = [(q disksAtRisk "")];
            })
            (tile {
              title = "Last backup";
              description = "Time since the borgmatic timer last fired; a failed run shows under Failed units.";
              w = 4;
              unit = "dtdurations";
              thresholds = [["green" null] ["orange" 7200] ["red" 21600]];
              links = linkTo "jobs";
              targets = [(q ''time() - node_systemd_timer_last_trigger_seconds{name="borgmatic.timer"}'' "")];
            })
            (tile {
              title = "TLS expires in";
              w = 4;
              unit = "dtdurations";
              thresholds = [["red" null] ["orange" 604800] ["green" 1814400]];
              links = linkTo "services";
              targets = [(q "min(probe_ssl_earliest_cert_expiry) - time()" "")];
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
              targets = [(q cpuBusy "")];
            })
            (gauge {
              title = "Memory";
              description = "Used by processes, excluding the reclaimable ZFS ARC.";
              w = 4;
              thresholds = [["green" null] ["orange" 75] ["red" 90]];
              links = linkTo "system";
              targets = [(q memUsed "")];
            })
            (gauge {
              title = "GPU";
              w = 4;
              thresholds = [["green" null] ["orange" 70] ["red" 90]];
              links = linkTo "system";
              targets = [(q "max(node_drm_gpu_busy_percent)" "")];
            })
            (gauge {
              title = "VRAM";
              w = 4;
              thresholds = [["green" null] ["orange" 80] ["red" 95]];
              links = linkTo "system";
              targets = [(q "100 * max(node_drm_memory_vram_used_bytes / node_drm_memory_vram_size_bytes)" "")];
            })
            (stat {
              title = "CPU temp";
              w = 4;
              unit = "celsius";
              decimals = 0;
              thresholds = [["green" null] ["orange" 75] ["red" 85]];
              links = linkTo "system";
              targets = [(q cpuTemp "")];
            })
            (gauge {
              title = "Fullest pool";
              w = 4;
              thresholds = [["green" null] ["orange" 80] ["red" 90]];
              links = linkTo "storage";
              targets = [(q "100 * max(zfs_pool_allocated_bytes / zfs_pool_size_bytes)" "")];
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
  };

  system = mkDashboard {
    name = "system";
    title = "Morpheus / System";
    sections = [
      {
        title = "Compute";
        lines = [
          [
            (cpuGraph {})
            (ts {
              title = "Memory";
              w = 12;
              unit = "bytes";
              stack = true;
              targets = [
                (q "node_memory_MemTotal_bytes - node_memory_MemAvailable_bytes - node_zfs_arc_size" "Processes")
                (q "node_zfs_arc_size" "ZFS ARC")
                (q "node_memory_MemAvailable_bytes - node_memory_MemFree_bytes" "Page cache")
                (q "node_memory_MemFree_bytes" "Free")
              ];
            })
          ]
          [
            (ts {
              title = "Load average";
              w = 12;
              h = 7;
              targets = [
                (q "node_load1" "1 min")
                (q "node_load5" "5 min")
                (q "node_load15" "15 min")
              ];
            })
            (ts {
              title = "GPU";
              w = 12;
              h = 7;
              unit = "percent";
              min = 0;
              overrides = [(rightAxis "Power" "watt") (rightAxis "VRAM" "bytes")];
              targets = [
                (q "max(node_drm_gpu_busy_percent)" "Busy")
                (q "max(${amdgpu "node_hwmon_power_average_watt"})" "Power")
                (q "max(node_drm_memory_vram_used_bytes)" "VRAM")
              ];
            })
          ]
          [
            (ts {
              title = "Power draw";
              description = "CPU package (RAPL) and GPU board power, stacked. Excludes drives, fans and PSU losses.";
              w = 16;
              unit = "watt";
              stack = true;
              targets = [
                (q cpuWatts "CPU")
                (q gpuWatts "GPU")
              ];
            })
            (stat {
              title = "Power now";
              w = 8;
              h = 8;
              unit = "watt";
              decimals = 0;
              colorMode = "none";
              targets = [(q "(${cpuWatts} or vector(0)) + (${gpuWatts} or vector(0))" "")];
            })
          ]
        ];
      }
      {
        title = "I/O";
        lines = [
          [
            (networkGraph {})
            (ts {
              title = "Disk I/O";
              w = 12;
              unit = "Bps";
              overrides = [(negY "Write")];
              targets = [
                (q "sum(${rate "node_disk_read_bytes_total{${physDisks}}"})" "Read")
                (q "sum(${rate "node_disk_written_bytes_total{${physDisks}}"})" "Write")
              ];
            })
          ]
        ];
      }
      {
        title = "Tailscale";
        lines = [
          [
            (ts {
              title = "Tailscale traffic by path";
              description = "direct = peer-to-peer; derp = relayed through Tailscale's servers.";
              w = 12;
              unit = "Bps";
              overrides = [(negY "Out .*")];
              targets = [
                (q "sum by (path) (${rate "tailscaled_inbound_bytes_total"}) > 0" "In {{path}}")
                (q "sum by (path) (${rate "tailscaled_outbound_bytes_total"}) > 0" "Out {{path}}")
              ];
            })
            (ts {
              title = "Dropped packets";
              w = 12;
              unit = "pps";
              overrides = [(negY "Out.*")];
              targets = [
                (q "sum(${rate "tailscaled_inbound_dropped_packets_total"}) or vector(0)" "In")
                (q "sum(${rate "tailscaled_outbound_dropped_packets_total"}) or vector(0)" "Out")
              ];
            })
          ]
          [
            (stat {
              title = "Relayed share";
              description = "Share of Tailscale traffic going through DERP relays instead of direct connections.";
              w = 8;
              unit = "percentunit";
              decimals = 1;
              thresholds = [["green" null] ["orange" 0.1] ["red" 0.5]];
              targets = [(q "(${tsBytes ''path="derp"''}) / ((${tsBytes ""}) > 0)" "")];
            })
            (stat {
              title = "Health warnings";
              w = 8;
              graphMode = "none";
              thresholds = [["green" null] ["orange" 1]];
              targets = [(q "sum(tailscaled_health_messages)" "")];
            })
            (stat {
              title = "Home DERP region";
              w = 8;
              graphMode = "none";
              colorMode = "none";
              targets = [(q "tailscaled_home_derp_region_id" "")];
            })
          ]
        ];
      }
      {
        title = "Thermals";
        lines = [
          [
            (ts {
              title = "Temperatures";
              w = 12;
              unit = "celsius";
              custom.fillOpacity = 0;
              targets = [
                (q (hwmonLabelled "Tctl|Tccd.*") "CPU {{label}}")
                (q (hwmonLabelled "edge|junction|mem") "GPU {{label}}")
                (q ''node_hwmon_temp_celsius{chip=~"nvme_.+", sensor="temp1"}'' "{{chip}}")
              ];
            })
            (ts {
              title = "Fans";
              w = 12;
              unit = "rotrpm";
              custom.fillOpacity = 0;
              description = "The GPU fan stops at idle (zero-RPM mode), so 0 is normal there.";
              targets = [
                (q "max(${amdgpu "node_hwmon_fan_rpm"})" "GPU fan")
                (q ''(node_hwmon_fan_rpm unless on(chip) node_hwmon_chip_names{chip_name="amdgpu"}) > 0'' "{{chip}} {{sensor}}")
              ];
            })
          ]
        ];
      }
    ];
  };

  storage = mkDashboard {
    name = "storage";
    title = "Morpheus / Storage";
    from = "now-30d";
    sections = [
      {
        title = "Pools";
        lines = [
          [
            (stat {
              title = "Pool health";
              w = 6;
              h = 6;
              colorMode = "background";
              graphMode = "none";
              textMode = "value_and_name";
              mappings = vmap {
                "0" = ["ONLINE" "green"];
                "1" = ["DEGRADED" "orange"];
                "2" = ["FAULTED" "red"];
                "3" = ["OFFLINE" "red"];
                "4" = ["UNAVAIL" "red"];
                "5" = ["REMOVED" "red"];
                "6" = ["SUSPENDED" "red"];
              };
              targets = [(q "zfs_pool_health" "{{pool}}")];
            })
            (bar {
              title = "Capacity used";
              w = 10;
              h = 6;
              unit = "percentunit";
              min = 0;
              max = 1;
              thresholds = [["green" null] ["orange" 0.8] ["red" 0.9]];
              targets = [
                (q "zfs_pool_allocated_bytes / zfs_pool_size_bytes" "{{pool}}")
                (q ''1 - node_filesystem_avail_bytes{mountpoint=~"/|/boot"} / node_filesystem_size_bytes'' "{{mountpoint}}")
              ];
            })
            (stat {
              title = "Full in";
              description = "Free space divided by the growth rate over the last 7 days. Blank when a pool isn't growing.";
              w = 8;
              h = 6;
              unit = "dtdurations";
              graphMode = "none";
              textMode = "value_and_name";
              thresholds = [["red" null] ["orange" 2592000] ["green" 15552000]];
              targets = [(q "zfs_pool_free_bytes / (deriv(zfs_pool_allocated_bytes[7d]) > 0)" "{{pool}}")];
            })
          ]
          [
            (ts {
              title = "Pool usage";
              w = 12;
              h = 9;
              unit = "percentunit";
              max = 1;
              custom.fillOpacity = 0;
              targets = [(q "zfs_pool_allocated_bytes / zfs_pool_size_bytes" "{{pool}}")];
            })
            (bar {
              title = "Largest datasets";
              w = 12;
              h = 9;
              unit = "bytes";
              color = {mode = "continuous-BlPu";};
              targets = [(qi ''sort_desc(topk(12, zfs_dataset_used_bytes{type="filesystem", name=~"[^/]+/[^/]+/[^/]+"}))'' "{{name}}")];
            })
          ]
          [
            (ts {
              title = "ZFS ARC / L2ARC hit ratio";
              w = 12;
              h = 7;
              unit = "percentunit";
              max = 1;
              targets = [
                (q "${rate "node_zfs_arc_hits"} / (${rate "node_zfs_arc_hits"} + ${rate "node_zfs_arc_misses"})" "ARC")
                (q "${rate "node_zfs_arc_l2_hits"} / (${rate "node_zfs_arc_l2_hits"} + ${rate "node_zfs_arc_l2_misses"} > 0)" "L2ARC")
              ];
            })
            (stat {
              title = "Free space";
              w = 12;
              h = 7;
              unit = "bytes";
              colorMode = "none";
              textMode = "value_and_name";
              targets = [
                (q "zfs_pool_free_bytes" "{{pool}}")
                (q ''node_filesystem_avail_bytes{mountpoint="/"}'' "root")
              ];
            })
          ]
          [
            (stat {
              title = "Scrub / resilver";
              w = 12;
              unit = "percentunit";
              decimals = 1;
              colorMode = "none";
              graphMode = "none";
              textMode = "value_and_name";
              noValue = "Idle";
              targets = [(qi "zpool_scan_progress_ratio * on(pool) group_left(function) (zpool_scan_active == 1)" "{{pool}} {{function}}")];
            })
            (stat {
              title = "Disks not ONLINE";
              w = 12;
              colorMode = "background";
              graphMode = "none";
              textMode = "value_and_name";
              thresholds = [["green" null] ["orange" 1] ["red" 2]];
              mappings = vdevState;
              noValue = "All ONLINE";
              targets = [(qi "zpool_vdev_state > 0" "{{pool}} {{device}} ({{vdev}})")];
            })
          ]
        ];
      }
      {
        title = "Disks";
        lines = [
          [
            (table {
              title = "Drive health";
              description = "Pending sectors are unreadable and waiting to be remapped; CRC errors point at the cable or port, not the disk.";
              w = 24;
              h = 11;
              decimals = 0;
              sortBy = [
                {
                  displayName = "Device";
                  desc = false;
                }
              ];
              targets = [
                (qt "(${driveInfo} * on(device) group_left(pool) max by (device, pool) (zpool_vdev_state)) or on(device) ${driveInfo}")
                (qt "max by (device) (zpool_vdev_state)")
                (qt "sum by (device) (zpool_vdev_errors)")
                (qt (smartRaw "Current_Pending_Sector"))
                (qt (smartRaw "Reallocated_Sector_Ct"))
                (qt (smartRaw "UDMA_CRC_Error_Count"))
                (qt ''max by (device) (smartctl_device_error_log_count{error_log_type="summary"})'')
                (qt "max by (device) (smartctl_device_media_errors)")
                (qt "max by (device) (smartctl_device_power_on_seconds) / 3600")
              ];
              transformations = [
                {
                  id = "merge";
                  options = {};
                }
                {
                  id = "organize";
                  options = {
                    excludeByName = {
                      Time = true;
                      "Value #A" = true;
                      model_name = true;
                      __name__ = true;
                    };
                    renameByName = {
                      device = "Device";
                      model_family = "Model";
                      serial_number = "Serial";
                      pool = "Pool";
                      "Value #B" = "ZFS state";
                      "Value #C" = "ZFS errors";
                      "Value #D" = "Pending";
                      "Value #E" = "Reallocated";
                      "Value #F" = "CRC errors";
                      "Value #G" = "ATA errors";
                      "Value #H" = "Media errors";
                      "Value #I" = "Power-on hours";
                    };
                    indexByName = lib.listToAttrs (lib.imap0 (i: n: lib.nameValuePair n i) [
                      "device"
                      "model_family"
                      "serial_number"
                      "pool"
                      "Value #B"
                      "Value #C"
                      "Value #D"
                      "Value #E"
                      "Value #F"
                      "Value #G"
                      "Value #H"
                      "Value #I"
                    ]);
                  };
                }
              ];
              overrides = [
                {
                  matcher = {
                    id = "byName";
                    options = "ZFS state";
                  };
                  properties = [
                    {
                      id = "mappings";
                      value = vdevState;
                    }
                    {
                      id = "custom.cellOptions";
                      value.type = "color-text";
                    }
                  ];
                }
                (cellColor "ZFS errors" [["transparent" null] ["red" 1]])
                (cellColor "Pending" [["transparent" null] ["red" 1]])
                (cellColor "Reallocated" [["transparent" null] ["orange" 1] ["red" 100]])
                (cellColor "CRC errors" [["transparent" null] ["orange" 1]])
                (cellColor "ATA errors" [["transparent" null] ["orange" 1]])
                (cellColor "Media errors" [["transparent" null] ["red" 1]])
              ];
            })
          ]
          [
            (stat {
              title = "SMART";
              w = 12;
              h = 8;
              colorMode = "background";
              graphMode = "none";
              textMode = "value_and_name";
              thresholds = [["red" null] ["green" 1]];
              mappings = vmap {
                "0" = ["FAIL" "red"];
                "1" = ["PASS" "green"];
              };
              targets = [(q "smartctl_device_smart_status" "{{device}}")];
            })
            (ts {
              title = "CRC errors per hour";
              description = "Link errors between the disk and its controller. A rising count means a bad cable, backplane slot or port.";
              w = 12;
              custom.fillOpacity = 0;
              targets = [(q ''max by (device) (increase(smartctl_device_attribute{attribute_name="UDMA_CRC_Error_Count", attribute_value_type="raw"}[1h])) * on(device) group_left(serial_number) max by (device, serial_number) (smartctl_device)'' "{{device}} {{serial_number}}")];
            })
          ]
          [
            (ts {
              title = "Disk temperatures";
              w = 12;
              h = 9;
              unit = "celsius";
              custom.fillOpacity = 0;
              targets = [(q ''smartctl_device_temperature{temperature_type="current"}'' "{{device}}")];
            })
            (bar {
              title = "NVMe wear";
              w = 12;
              h = 9;
              unit = "percent";
              min = 0;
              max = 100;
              thresholds = [["green" null] ["orange" 70] ["red" 90]];
              targets = [(q "smartctl_device_percentage_used" "{{device}}")];
            })
          ]
        ];
      }
    ];
  };

  services = mkDashboard {
    name = "services";
    title = "Morpheus / Services";
    sections = [
      {
        title = "Availability";
        lines = [
          [(serviceStatus // {links = [];})]
          [
            (ts {
              title = "Response time";
              w = 16;
              unit = "s";
              custom.fillOpacity = 0;
              targets = [(q "probe_duration_seconds" "{{service}}")];
            })
            (stat {
              title = "TLS certificate expires in";
              w = 8;
              h = 8;
              unit = "dtdurations";
              graphMode = "none";
              thresholds = [["red" null] ["orange" 604800] ["green" 1814400]];
              targets = [(q "min(probe_ssl_earliest_cert_expiry) - time()" "")];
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
              targets = [(q "histogram_quantile(0.95, sum by (le, site) (${rate ''nginxlog_http_response_time_seconds_hist_bucket{site!~"|_|localhost"}''}))" "{{site}}")];
            })
          ]
        ];
      }
      {
        title = "Photos & tasks";
        lines = [
          [
            (stat {
              title = "Immich users";
              w = 4;
              graphMode = "none";
              colorMode = "none";
              targets = [(q "max(immich_users_total)" "")];
            })
            (stat {
              title = "Immich jobs failed (24h)";
              w = 4;
              graphMode = "none";
              thresholds = [["green" null] ["orange" 1]];
              targets = [(q ''sum(increase(${keepName ''{__name__=~"immich_jobs_.+_failed(_total)?"}''}[24h:5m])) or vector(0)'' "")];
            })
            (stat {
              title = "Tasks";
              w = 4;
              colorMode = "none";
              targets = [(q "vikunja_task_count" "")];
            })
            (stat {
              title = "Projects";
              w = 4;
              colorMode = "none";
              graphMode = "none";
              targets = [(q "vikunja_project_count" "")];
            })
            (stat {
              title = "Attachments";
              w = 4;
              colorMode = "none";
              graphMode = "none";
              targets = [(q "vikunja_attachments_count" "")];
            })
            (stat {
              title = "Vikunja users";
              w = 4;
              colorMode = "none";
              graphMode = "none";
              targets = [(q "vikunja_user_count" "")];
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
  };

  media = mkDashboard {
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
              targets = [(q "sonarr_series_total" "")];
            })
            (stat {
              title = "Episodes on disk";
              w = 4;
              colorMode = "none";
              targets = [(q "sonarr_episode_downloaded_total" "")];
            })
            (stat {
              title = "Episodes missing";
              w = 4;
              graphMode = "none";
              thresholds = [["green" null] ["orange" 1]];
              targets = [(q "sonarr_episode_missing_total" "")];
            })
            (stat {
              title = "Movies";
              w = 4;
              colorMode = "none";
              targets = [(q "radarr_movie_total" "")];
            })
            (stat {
              title = "Movies missing";
              w = 4;
              graphMode = "none";
              thresholds = [["green" null] ["orange" 1]];
              targets = [(q "radarr_movie_missing_total" "")];
            })
            (stat {
              title = "Download queue";
              w = 4;
              colorMode = "none";
              # Each exporter drops its queue metric while that queue is empty.
              targets = [(q ''sum({__name__=~"(sonarr|radarr)_queue_total"}) or vector(0)'' "")];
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
              targets = [(q "transmission_torrents_active" "")];
            })
            (stat {
              title = "Downloading";
              w = 4;
              colorMode = "none";
              targets = [(q ''transmission_torrents_by_status{status="downloading"}'' "")];
            })
            (stat {
              title = "Seeding";
              w = 4;
              colorMode = "none";
              targets = [(q ''transmission_torrents_by_status{status="seeding"}'' "")];
            })
            (stat {
              title = "Errored";
              w = 4;
              graphMode = "none";
              thresholds = [["green" null] ["orange" 1]];
              targets = [(q "transmission_torrents_errored" "")];
            })
            (stat {
              title = "Ratio (all-time)";
              w = 4;
              graphMode = "none";
              decimals = 2;
              thresholds = [["orange" null] ["green" 1]];
              noValue = "—";
              targets = [(q "transmission_uploaded_bytes_total / (transmission_downloaded_bytes_total > 0)" "")];
            })
            (stat {
              title = "Stats age";
              description = "Time since the transmission-metrics timer last wrote its stats; it runs every 30 s.";
              w = 4;
              unit = "s";
              graphMode = "none";
              thresholds = [["green" null] ["orange" 120] ["red" 600]];
              targets = [(q ''time() - node_textfile_mtime_seconds{file=~".*transmission.prom"}'' "")];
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
            (stat {
              title = "Transferred (all-time)";
              w = 8;
              h = 8;
              unit = "bytes";
              colorMode = "none";
              graphMode = "none";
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
            (stat {
              title = "VPN handshake age";
              description = "WireGuard re-handshakes every ~2 minutes while traffic flows.";
              w = 6;
              h = 8;
              unit = "s";
              graphMode = "none";
              thresholds = [["green" null] ["orange" 180] ["red" 300]];
              targets = [(q "time() - max(wireguard_latest_handshake_seconds)" "")];
            })
          ]
        ];
      }
    ];
  };

  jobs = mkDashboard {
    name = "jobs";
    title = "Morpheus / CI & jobs";
    from = "now-24h";
    sections = [
      {
        title = "Hydra";
        lines = [
          [
            (stat {
              title = "Queued builds";
              w = 4;
              colorMode = "none";
              targets = [(q "hydraqueuerunner_builds_unfinished" "")];
            })
            (stat {
              title = "Steps building";
              w = 4;
              colorMode = "none";
              targets = [(q "hydraqueuerunner_steps_building" "")];
            })
            (stat {
              title = "Steps runnable";
              w = 4;
              colorMode = "none";
              targets = [(q "hydraqueuerunner_steps_runnable" "")];
            })
            (stat {
              title = "Builders in use";
              w = 4;
              colorMode = "none";
              graphMode = "none";
              targets = [(q "hydraqueuerunner_machines_in_use" "")];
            })
            (stat {
              title = "Builds finished (24h)";
              w = 4;
              colorMode = "none";
              graphMode = "none";
              decimals = 0;
              targets = [(q "increase(hydraqueuerunner_builds_finished[24h])" "")];
            })
            (stat {
              title = "Step success rate (24h)";
              # Despite their names, builds_succeeded/failed count build steps while builds_finished counts builds.
              description = "Share of build steps (individual derivations) that succeeded.";
              w = 4;
              unit = "percentunit";
              graphMode = "none";
              decimals = 0;
              thresholds = [["red" null] ["orange" 0.8] ["green" 0.95]];
              noValue = "No builds";
              targets = [(q "increase(hydraqueuerunner_builds_succeeded[24h]) / ((increase(hydraqueuerunner_builds_succeeded[24h]) + increase(hydraqueuerunner_builds_failed[24h])) > 0)" "")];
            })
          ]
          [
            (ts {
              title = "Build steps";
              w = 12;
              stack = true;
              targets = [
                (q "hydraqueuerunner_steps_building" "Building")
                (q "hydraqueuerunner_steps_runnable" "Runnable")
                (q "hydraqueuerunner_steps_waiting" "Waiting")
              ];
            })
            (ts {
              title = "Build steps finished per hour";
              w = 12;
              custom.drawStyle = "bars";
              stack = true;
              overrides = [(fixedColor "Failed" "red")];
              targets = [
                (q "increase(hydraqueuerunner_builds_succeeded[1h])" "Succeeded")
                (q "increase(hydraqueuerunner_builds_failed[1h])" "Failed")
              ];
            })
          ]
          [
            (stat {
              title = "Builder last ping";
              w = 6;
              unit = "s";
              colorMode = "background";
              graphMode = "none";
              textMode = "value_and_name";
              thresholds = [["green" null] ["orange" 120] ["red" 600]];
              targets = [(q "time() - hydraqueuerunner_machine_last_ping_timestamp" "{{hostname}}")];
            })
            (stat {
              title = "Builder consecutive failures";
              w = 6;
              colorMode = "background";
              graphMode = "none";
              textMode = "value_and_name";
              thresholds = [["green" null] ["orange" 1] ["red" 3]];
              targets = [(q "hydraqueuerunner_machine_consecutive_failures" "{{hostname}}")];
            })
            (stat {
              title = "Aborted jobs (24h)";
              w = 6;
              graphMode = "none";
              decimals = 0;
              thresholds = [["green" null] ["red" 1]];
              targets = [(q "increase(hydraqueuerunner_aborted_jobs_total[24h])" "")];
            })
            (stat {
              title = "Overflow copy failures (24h)";
              description = "Copies from the overflow store to the default store that failed.";
              w = 6;
              graphMode = "none";
              decimals = 0;
              thresholds = [["green" null] ["red" 1]];
              targets = [(q "increase(hydraqueuerunner_overflow_copies_failed_total[24h])" "")];
            })
          ]
          [
            (ts {
              title = "Queue wait time";
              description = "How long builds wait in the queue before a builder picks them up.";
              w = 12;
              unit = "s";
              custom.fillOpacity = 0;
              targets = [
                (q "histogram_quantile(0.5, sum by (le, machine_type) (rate(hydraqueuerunner_job_wait_time_seconds_bucket[1h])))" "p50 {{machine_type}}")
                (q "histogram_quantile(0.95, sum by (le, machine_type) (rate(hydraqueuerunner_job_wait_time_seconds_bucket[1h])))" "p95 {{machine_type}}")
              ];
            })
            (ts {
              title = "Average step time";
              w = 12;
              unit = "ms";
              stack = true;
              targets = [
                (q "hydraqueuerunner_steps_avg_build_time_ms" "Build")
                (q "hydraqueuerunner_steps_avg_import_time_ms" "Import")
                (q "hydraqueuerunner_steps_avg_upload_time_ms" "Upload")
              ];
            })
          ]
          [
            (ts {
              title = "Average closure size";
              description = "Mean output closure size of builds finished in the last hour.";
              w = 12;
              unit = "bytes";
              custom.fillOpacity = 0;
              targets = [(q "increase(hydraqueuerunner_build_closure_size_bytes_sum[1h]) / (increase(hydraqueuerunner_build_closure_size_bytes_count[1h]) > 0)" "{{machine_type}}")];
            })
            (ts {
              title = "Jobs per builder";
              w = 12;
              stack = true;
              targets = [(q "hydraqueuerunner_machine_current_jobs" "{{hostname}}")];
            })
          ]
          [
            (ts {
              title = "Builder time per hour";
              description = "Time builders spent on steps; 3600 s/h equals one build running the whole hour.";
              w = 12;
              unit = "s";
              custom.drawStyle = "bars";
              stack = true;
              targets = [
                (q "sum(increase(hydraqueuerunner_machine_total_step_build_time_ms[1h])) / 1000" "Build")
                (q "sum(increase(hydraqueuerunner_machine_total_step_import_time_ms[1h])) / 1000" "Import")
                (q "sum(increase(hydraqueuerunner_machine_total_step_upload_time_ms[1h])) / 1000" "Upload")
              ];
            })
            (ts {
              title = "Steps queued vs finished per hour";
              w = 12;
              custom.fillOpacity = 0;
              targets = [
                (q "increase(hydraqueuerunner_queue_steps_created_total[1h])" "Queued")
                (q "sum(increase(hydraqueuerunner_machine_steps_done[1h]))" "Finished")
              ];
            })
          ]
        ];
      }
      {
        title = "Backups";
        lines = [
          [
            (stat {
              title = "Last successful backup";
              description = "When borg-metrics last ran; it runs only after borgmatic succeeds.";
              w = 4;
              unit = "dtdurations";
              graphMode = "none";
              thresholds = [["green" null] ["orange" 7200] ["red" 21600]];
              targets = [(q ''time() - node_textfile_mtime_seconds{file=~".*/borg.prom"}'' "")];
            })
            (stat {
              title = "Repository size";
              description = "Space used at BorgBase after deduplication and compression.";
              w = 4;
              unit = "bytes";
              colorMode = "none";
              targets = [(q "borg_repo_stored_bytes" "")];
            })
            (stat {
              title = "Space saved";
              description = "Original size of all archives divided by what is stored.";
              w = 4;
              unit = "suffix:×";
              decimals = 1;
              colorMode = "none";
              graphMode = "none";
              targets = [(q "borg_repo_original_bytes / borg_repo_stored_bytes" "")];
            })
            (stat {
              title = "Archives";
              w = 4;
              colorMode = "none";
              graphMode = "none";
              targets = [(q "borg_repo_archives" "")];
            })
            (stat {
              title = "Last backup added";
              description = "New deduplicated data the latest archive added to the repository.";
              w = 4;
              unit = "bytes";
              colorMode = "none";
              targets = [(q "borg_last_archive_added_bytes" "")];
            })
            (stat {
              title = "Last backup took";
              w = 4;
              unit = "s";
              colorMode = "none";
              targets = [(q "borg_last_archive_duration_seconds" "")];
            })
          ]
          [
            (ts {
              title = "Repository size";
              w = 12;
              unit = "bytes";
              targets = [(q "borg_repo_stored_bytes" "Stored")];
            })
            (ts {
              title = "Data added per backup";
              w = 12;
              unit = "bytes";
              custom.lineInterpolation = "stepAfter";
              targets = [(q "borg_last_archive_added_bytes" "Added")];
            })
          ]
        ];
      }
      {
        title = "Scheduled jobs";
        lines = [
          [
            (stat {
              title = "Last run";
              description = "A timer that never fired is left out; check `systemctl list-timers`.";
              w = 12;
              h = 7;
              unit = "dtdurations";
              colorMode = "none";
              graphMode = "none";
              textMode = "value_and_name";
              transformations = [stripUnitSuffix];
              targets = [(q ''(time() - node_systemd_timer_last_trigger_seconds) and node_systemd_timer_last_trigger_seconds{name=~"(borgmatic|immich-stack|nix-gc|nix-optimise|zfs-scrub|zpool-trim|acme-renew-.+)\\.timer"} > 0'' "{{name}}")];
            })
            (stat {
              title = "Job state";
              w = 12;
              h = 7;
              colorMode = "background";
              graphMode = "none";
              textMode = "value_and_name";
              thresholds = [["green" null] ["red" 1]];
              mappings = vmap {
                "0" = ["OK" "green"];
                "1" = ["FAILED" "red"];
              };
              transformations = [stripUnitSuffix];
              targets = [(q ''node_systemd_unit_state{state="failed", name=~"(${watchedUnits})\\.service"}'' "{{name}}")];
            })
          ]
          [
            (stat {
              title = "Failed units";
              w = 24;
              h = 4;
              colorMode = "background";
              graphMode = "none";
              textMode = "name";
              noValue = "None";
              thresholds = [["red" null]];
              targets = [(q ''node_systemd_unit_state{state="failed"} == 1'' "{{name}}")];
            })
          ]
        ];
      }
    ];
  };
in {
  inherit home system storage services media jobs;
}
