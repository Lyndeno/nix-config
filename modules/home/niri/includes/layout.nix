# https://github.com/YaLTeR/niri/wiki/Configuration:-Layout
{config, ...}: let
  inherit (config.lib.stylix.colors.withHashtag) base00 base01 base03 base0D;
in {
  wayland.windowManager.niri.settings = {
    blur.passes = 4;

    overview.backdrop-color = base01;

    layout = {
      gaps = 16;
      background-color = base00;

      center-focused-column = "never";
      always-center-single-column = {};

      # Widths that switch-preset-column-width (Mod+R) toggles between.
      preset-column-widths._children = [
        {proportion = 0.33333;}
        {proportion = 0.5;}
        {proportion = 0.66667;}
      ];
      default-column-width.proportion = 0.5;

      focus-ring = {
        width = 4;
        active-color = base0D;
        inactive-color = base03;
      };

      border = {
        off = {};
        width = 4;
      };

      shadow = {
        on = {};
        softness = 30;
        spread = 5;
        offset._props = {
          x = 0;
          y = 5;
        };
        color = "#0007";
      };
    };
  };
}
