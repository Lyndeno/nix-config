{
  q,
  vmap,
  fixedColor,
  stripUnitSuffix,
  stat,
  ts,
  mkDashboard,
  watchedUnits,
  number,
  ...
}:
mkDashboard {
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
            expr = "hydraqueuerunner_builds_unfinished";
          })
          (stat {
            title = "Steps building";
            w = 4;
            colorMode = "none";
            expr = "hydraqueuerunner_steps_building";
          })
          (stat {
            title = "Steps runnable";
            w = 4;
            colorMode = "none";
            expr = "hydraqueuerunner_steps_runnable";
          })
          (number {
            title = "Builders in use";
            w = 4;
            colorMode = "none";
            expr = "hydraqueuerunner_machines_in_use";
          })
          (number {
            title = "Builds finished (24h)";
            w = 4;
            colorMode = "none";
            decimals = 0;
            expr = "increase(hydraqueuerunner_builds_finished[24h])";
          })
          (number {
            title = "Step success rate (24h)";
            # Despite their names, builds_succeeded/failed count build steps while builds_finished counts builds.
            description = "Share of build steps (individual derivations) that succeeded.";
            w = 4;
            unit = "percentunit";
            decimals = 0;
            thresholds = [["red" null] ["orange" 0.8] ["green" 0.95]];
            noValue = "No builds";
            expr = "increase(hydraqueuerunner_builds_succeeded[24h]) / ((increase(hydraqueuerunner_builds_succeeded[24h]) + increase(hydraqueuerunner_builds_failed[24h])) > 0)";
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
          (number {
            title = "Builder last ping";
            w = 6;
            unit = "s";
            colorMode = "background";
            textMode = "value_and_name";
            thresholds = [["green" null] ["orange" 120] ["red" 600]];
            targets = [(q "time() - hydraqueuerunner_machine_last_ping_timestamp" "{{hostname}}")];
          })
          (number {
            title = "Builder consecutive failures";
            w = 6;
            colorMode = "background";
            textMode = "value_and_name";
            thresholds = [["green" null] ["orange" 1] ["red" 3]];
            targets = [(q "hydraqueuerunner_machine_consecutive_failures" "{{hostname}}")];
          })
          (number {
            title = "Aborted jobs (24h)";
            w = 6;
            decimals = 0;
            thresholds = [["green" null] ["red" 1]];
            expr = "increase(hydraqueuerunner_aborted_jobs_total[24h])";
          })
          (number {
            title = "Overflow copy failures (24h)";
            description = "Copies from the overflow store to the default store that failed.";
            w = 6;
            decimals = 0;
            thresholds = [["green" null] ["red" 1]];
            expr = "increase(hydraqueuerunner_overflow_copies_failed_total[24h])";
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
          (number {
            title = "Last successful backup";
            description = "When borg-metrics last ran; it runs only after borgmatic succeeds.";
            w = 4;
            unit = "dtdurations";
            thresholds = [["green" null] ["orange" 7200] ["red" 21600]];
            expr = ''time() - node_textfile_mtime_seconds{file=~".*/borg.prom"}'';
          })
          (stat {
            title = "Repository size";
            description = "Space used at BorgBase after deduplication and compression.";
            w = 4;
            unit = "bytes";
            colorMode = "none";
            expr = "borg_repo_stored_bytes";
          })
          (number {
            title = "Space saved";
            description = "Original size of all archives divided by what is stored.";
            w = 4;
            unit = "suffix:×";
            decimals = 1;
            colorMode = "none";
            expr = "borg_repo_original_bytes / borg_repo_stored_bytes";
          })
          (number {
            title = "Archives";
            w = 4;
            colorMode = "none";
            expr = "borg_repo_archives";
          })
          (stat {
            title = "Last backup added";
            description = "New deduplicated data the latest archive added to the repository.";
            w = 4;
            unit = "bytes";
            colorMode = "none";
            expr = "borg_last_archive_added_bytes";
          })
          (stat {
            title = "Last backup took";
            w = 4;
            unit = "s";
            colorMode = "none";
            expr = "borg_last_archive_duration_seconds";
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
          (number {
            title = "Last run";
            description = "A timer that never fired is left out; check `systemctl list-timers`.";
            w = 12;
            h = 7;
            unit = "dtdurations";
            colorMode = "none";
            textMode = "value_and_name";
            transformations = [stripUnitSuffix];
            targets = [(q ''(time() - node_systemd_timer_last_trigger_seconds) and node_systemd_timer_last_trigger_seconds{name=~"(borgmatic|immich-stack|nix-gc|nix-optimise|zfs-scrub|zpool-trim|acme-renew-.+)\\.timer"} > 0'' "{{name}}")];
          })
          (number {
            title = "Job state";
            w = 12;
            h = 7;
            colorMode = "background";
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
          (number {
            title = "Failed units";
            w = 24;
            h = 4;
            colorMode = "background";
            textMode = "name";
            noValue = "None";
            thresholds = [["red" null]];
            targets = [(q ''node_systemd_unit_state{state="failed"} == 1'' "{{name}}")];
          })
        ]
      ];
    }
  ];
}
