# PromQL fragments used on more than one panel.
{rate, ...}: let
  cpuWatts = "sum(${rate "node_rapl_package_joules_total"})";
  gpuWatts = ''max(${amdgpu "node_hwmon_power_average_watt"})'';
  tsBytes = filter: "sum(${rate "tailscaled_inbound_bytes_total{${filter}}"}) + sum(${rate "tailscaled_outbound_bytes_total{${filter}}"})";
  # Drops the catch-all vhost and nixarr's internal 127.0.0.1:<port> proxies, which our own jobs poll.
  siteFilter = ''site!~"|_|localhost|127\\.0\\.0\\.1:.*"'';
  siteRate = metric: filter: "sum by (site) (${rate "nginxlog_http_${metric}{${siteFilter}${filter}}"})";
  textfileAge = name: ''time() - max(node_textfile_mtime_seconds{file=~".*/${name}\\.prom"})'';
  # 1 while a textfile job reports success and wrote within maxAge seconds; 0 if it is failing, stale or missing.
  collectorOk = name: maxAge: ''(min(textfile_job_success{name="${name}"}) and on() (${textfileAge name} < ${toString maxAge})) or on() vector(0)'';
  hwmonLabelled = labels: ''node_hwmon_temp_celsius * on(chip, sensor) group_left(label) node_hwmon_sensor_label{label=~"${labels}"}'';
  cpuTemp = ''max(node_hwmon_temp_celsius * on(chip, sensor) group_left(label) node_hwmon_sensor_label{label="Tctl"})'';
  amdgpu = metric: ''${metric} * on(chip) group_left() node_hwmon_chip_names{chip_name="amdgpu"}'';
  physDisks = ''device=~"nvme[0-9]+n[0-9]+|sd[a-z]+"'';
  cpuBusy = ''100 * (1 - avg(${rate ''node_cpu_seconds_total{mode="idle"}''}))'';
  memUsed = "100 * (1 - (node_memory_MemAvailable_bytes + node_zfs_arc_size) / node_memory_MemTotal_bytes)";
  # Keeps the node job labels so it subtracts from node_memory_*; 0 on hosts without zram.
  zramUsed = "(sum without (device) (zram_memory_used_bytes) or 0 * node_memory_MemTotal_bytes)";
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
      or ((${collectorOk "zpool" 300}) == 0)
    ) or vector(0)'';
in {
  inherit cpuWatts gpuWatts tsBytes siteFilter siteRate textfileAge collectorOk cpuTemp hwmonLabelled amdgpu physDisks cpuBusy memUsed zramUsed watchedUnits smartRaw driveInfo disksAtRisk;
}
