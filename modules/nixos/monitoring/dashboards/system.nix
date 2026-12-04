{
  q,
  negY,
  rightAxis,
  stat,
  ts,
  rate,
  mkDashboard,
  cpuWatts,
  gpuWatts,
  tsBytes,
  hwmonLabelled,
  amdgpu,
  physDisks,
  cpuGraph,
  networkGraph,
  number,
  zramUsed,
  ...
}:
mkDashboard {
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
              (q "node_memory_MemTotal_bytes - node_memory_MemAvailable_bytes - node_zfs_arc_size - ${zramUsed}" "Processes")
              (q zramUsed "zram")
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
            expr = "(${cpuWatts} or vector(0)) + (${gpuWatts} or vector(0))";
          })
        ]
        [
          (ts {
            title = "Swap";
            description = "Swapped out is what the kernel has paged out; zram RAM is what holding it compressed costs.";
            w = 16;
            unit = "bytes";
            targets = [
              (q "node_memory_SwapTotal_bytes - node_memory_SwapFree_bytes" "Swapped out")
              (q zramUsed "zram RAM")
            ];
          })
          (number {
            title = "zram compression";
            description = "Data stored in zram divided by the RAM it uses.";
            w = 8;
            h = 8;
            unit = "suffix:×";
            decimals = 1;
            colorMode = "none";
            expr = "sum(zram_original_bytes) / (sum(zram_memory_used_bytes) > 0)";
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
            expr = "(${tsBytes ''path="derp"''}) / ((${tsBytes ""}) > 0)";
          })
          (number {
            title = "Health warnings";
            w = 8;
            thresholds = [["green" null] ["orange" 1]];
            expr = "sum(tailscaled_health_messages)";
          })
          (number {
            title = "Home DERP region";
            w = 8;
            colorMode = "none";
            expr = "tailscaled_home_derp_region_id";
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
}
