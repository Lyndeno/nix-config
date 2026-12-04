# Grafana dashboards for morpheus: a short home dashboard whose tiles link to
# five detailed ones. Sections are lists of lines; each line's panel widths sum
# to 24 and the layout function assigns grid positions, so Grafana stacks them
# in reading order on phones.
{lib}: let
  helpers = import ./lib.nix {inherit lib;};
  queries = import ./queries.nix helpers;
  shared = helpers // queries;
  args = shared // import ./panels.nix shared // {inherit lib;};
in
  lib.genAttrs ["home" "system" "storage" "services" "media" "jobs"] (name: import ./${name}.nix args)
