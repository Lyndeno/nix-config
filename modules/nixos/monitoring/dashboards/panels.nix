# Panels and value mappings shared between dashboards.
{
  linkTo,
  q,
  vmap,
  negY,
  stat,
  ts,
  rate,
  ...
}: let
  vdevState = vmap {
    "0" = ["ONLINE" "green"];
    "1" = ["DEGRADED" "orange"];
    "2" = ["FAULTED" "red"];
    "3" = ["OFFLINE" "red"];
    "4" = ["UNAVAIL" "red"];
    "5" = ["REMOVED" "red"];
    "6" = ["OTHER" "red"];
    "7" = ["NO DATA" "red"];
  };

  poolHealth = vmap {
    "0" = ["ONLINE" "green"];
    "1" = ["DEGRADED" "orange"];
    "2" = ["FAULTED" "red"];
    "3" = ["OFFLINE" "red"];
    "4" = ["UNAVAIL" "red"];
    "5" = ["REMOVED" "red"];
    "6" = ["SUSPENDED" "red"];
  };

  # Shared between Home and Services.
  serviceStatus = args:
    stat ({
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
      }
      // args);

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
in {
  inherit vdevState poolHealth serviceStatus cpuGraph networkGraph;
}
