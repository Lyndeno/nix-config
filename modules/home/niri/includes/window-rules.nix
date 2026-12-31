# https://github.com/YaLTeR/niri/wiki/Configuration:-Window-Rules
# Later rules override earlier ones, so these are ordered lists.
let
  matchAppIds = map (app-id: {match._props = {inherit app-id;};});

  castColor = "#f38ba8";
  castColorDark = "#7d0d2d";
in {
  wayland.windowManager.niri.settings._children = [
    # aerc HTML email previews in qutebrowser.
    {
      window-rule = {
        match._props.app-id = "^qutebrowser-aerc$";
        open-floating = true;
        default-window-height.proportion = 0.7;
        default-column-width.proportion = 0.7;
        focus-ring.active-color = "#ffffff";
      };
    }
    # Firefox picture-in-picture, for both host ("firefox") and Flatpak ("org.mozilla.firefox").
    {
      window-rule = {
        match._props = {
          app-id = "firefox$";
          title = "^Picture-in-Picture$";
        };
        open-floating = true;
        default-floating-position._props = {
          x = 32;
          y = 32;
          relative-to = "bottom-left";
        };
      };
    }
    # Indicate screencasted windows with red colors.
    {
      window-rule = {
        match._props.is-window-cast-target = true;
        focus-ring = {
          active-color = castColor;
          inactive-color = castColorDark;
        };
        border.inactive-color = castColorDark;
        shadow = {
          color = "${castColorDark}70";
          spread = 20;
        };
        tab-indicator = {
          active-color = castColor;
          inactive-color = castColorDark;
        };
      };
    }
    # Block out password managers from screen capture.
    {
      window-rule = {
        _children = matchAppIds [
          "^org\\.keepassxc\\.KeePassXC$"
          "^org\\.gnome\\.World\\.Secrets$"
          "1password$"
        ];
        block-out-from = "screen-capture";
      };
    }
    # Hover windows, e.g. alacritty --class hover.
    {
      window-rule = {
        _children = matchAppIds [
          "^hover$"
          "^org\\.gnome\\.Nautilus$"
        ];
        open-floating = true;
        default-window-height.proportion = 0.8;
        default-column-width.proportion = 0.8;
      };
    }
    {
      window-rule = {
        match._props.is-floating = true;
        background-effect.xray = false;
      };
    }
    # These apps draw a translucent sidebar, tab bar, or background (see
    # modules/home/wlroots/gtk.nix and modules/home/qutebrowser/default.nix);
    # blur what shows through them, and drop the opaque border backing so the
    # blur isn't covered up.
    {
      window-rule = {
        _children = matchAppIds [
          "^hover$"
          "^Alacritty$"
          "^org\\.gnome\\.Nautilus$"
          "^org\\.gnome\\.Fractal$"
          # Matches the aerc preview windows (app-id "qutebrowser-aerc") too.
          "qutebrowser"
        ];
        draw-border-with-background = false;
        background-effect.blur = true;
      };
    }
    # Menus are separate surfaces, so niri can blur what is under them.
    # The radius matches libadwaita's $popover_radius so the blur follows the
    # menu's own rounded corners instead of squaring them off.
    {
      window-rule = {
        _children = matchAppIds [
          "^org\\.gnome\\.Nautilus$"
          "^org\\.gnome\\.Fractal$"
          "qutebrowser"
        ];
        popups = {
          geometry-corner-radius = 15;
          background-effect.blur = true;
        };
      };
    }
    # Rounded corners for all windows.
    {
      window-rule = {
        geometry-corner-radius = 12;
        clip-to-geometry = true;
      };
    }

    # Block out mako notifications from screencasts.
    {
      layer-rule = {
        match._props.namespace = "^notifications$";
        block-out-from = "screencast";
      };
    }
    {
      layer-rule = {
        match._props.namespace = "^awww-daemon$";
        place-within-backdrop = true;
      };
    }
    {
      layer-rule = {
        match._props.namespace = "^waybar$";
        background-effect.blur = true;
        popups = {
          geometry-corner-radius = 6;
          opacity = 0.85;
          background-effect = {
            blur = true;
            xray = false;
          };
        };
      };
    }
    # Covers the launcher (Overlay layer) and mako notifications (Top layer)
    # too, so they don't need their own namespace-based rule.
    {
      layer-rule = {
        _children = [
          {match._props.layer = "top";}
          {match._props.layer = "overlay";}
        ];
        background-effect = {
          blur = true;
          xray = false;
        };
      };
    }
    {
      layer-rule = {
        match._props.namespace = "^selection$";
        background-effect = {
          blur = false;
          xray = false;
        };
      };
    }
  ];
}
