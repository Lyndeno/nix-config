# Panel and layout helpers shared by every dashboard.
{lib, ...}: let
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
    # A single query with no legend can be given as `expr` instead of `targets`.
    expr ? null,
    targets ? [(q expr "")],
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

  # A plain number: a stat without the sparkline.
  number = args: stat ({graphMode = "none";} // args);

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
in {
  inherit ds uids linkTo q qi qt mkTargets steps vmap reduce negY rightAxis fixedColor stripUnitSuffix panel stat number tile gauge bar table cellColor ts rate keepName layout mkDashboard;
}
