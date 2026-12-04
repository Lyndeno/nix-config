{
  lib,
  q,
  qi,
  qt,
  vmap,
  stat,
  bar,
  table,
  cellColor,
  ts,
  rate,
  mkDashboard,
  smartRaw,
  driveInfo,
  vdevState,
  number,
  ...
}:
mkDashboard {
  name = "storage";
  title = "Morpheus / Storage";
  from = "now-30d";
  sections = [
    {
      title = "Pools";
      lines = [
        [
          (number {
            title = "Pool health";
            w = 6;
            h = 6;
            colorMode = "background";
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
          (number {
            title = "Full in";
            description = "Free space divided by the growth rate over the last 7 days. Blank when a pool isn't growing.";
            w = 8;
            h = 6;
            unit = "dtdurations";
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
          (number {
            title = "Scrub / resilver";
            w = 12;
            unit = "percentunit";
            decimals = 1;
            colorMode = "none";
            textMode = "value_and_name";
            noValue = "Idle";
            targets = [(qi "zpool_scan_progress_ratio * on(pool) group_left(function) (zpool_scan_active == 1)" "{{pool}} {{function}}")];
          })
          (number {
            title = "Disks not ONLINE";
            w = 12;
            colorMode = "background";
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
          (number {
            title = "SMART";
            w = 12;
            h = 8;
            colorMode = "background";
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
}
