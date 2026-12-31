{
  pkgs,
  lib,
  ...
}: let
  # Indices past the last workspace refer to the bottommost (empty) one.
  workspaceBinds = lib.mergeAttrsList (map (i: {
    "Mod+${toString i}".focus-workspace = i;
    "Mod+Ctrl+${toString i}".move-column-to-workspace = i;
  }) (lib.range 1 9));

  titled = title: spawn: {
    _props.hotkey-overlay-title = title;
    inherit spawn;
  };
  # Works even when the session is locked.
  locked = spawn: {
    _props.allow-when-locked = true;
    inherit spawn;
  };
  # Limits how fast the wheel scrolls through workspaces.
  cooldown = action: {_props.cooldown-ms = 150;} // action;

  volume = arg: locked [(lib.getExe pkgs.wob-volume) arg];
  brightness = arg: locked [(lib.getExe pkgs.wob-brightness) arg];
  player = arg: locked [(lib.getExe pkgs.playerctl) arg];
  nav = title: arg: titled title [(lib.getExe pkgs.vim-niri-nav) arg];
in {
  wayland.windowManager.niri.settings.binds =
    {
      # Mod is Super on a TTY, and Alt when niri runs in a window.
      "Mod+Shift+Slash".show-hotkey-overlay = {};

      # Programs
      "Mod+T".spawn = "alacritty";
      "Mod+D".spawn = "fuzzel";
      "Super+Alt+L".spawn = "lock-screen";
      "Mod+Slash".spawn = ["1password" "--quick-access"];
      "Mod+E" = titled "Open Email" ["alacritty" "--class" "hover" "-e" "aerc"];
      "Mod+Y" = titled "Clipboard History" (lib.getExe' pkgs.cliphist "cliphist-fuzzel-img");
      "Mod+N" = titled "WiFi Menu" ["iwmenu" "--launcher" "fuzzel"];
      "Mod+B" = titled "Bluetooth Menu" ["bzmenu" "--launcher" "fuzzel"];
      "Mod+P" = titled "Sound Menu" ["pwmenu" "--launcher" "fuzzel"];
      "Mod+A" = titled "Webcam Picker" "webcam-picker";

      # Volume, brightness and media
      "XF86AudioRaiseVolume" = volume "up";
      "XF86AudioLowerVolume" = volume "down";
      "XF86AudioMute" = volume "mute";
      "XF86AudioMicMute" = volume "mic-mute";
      "XF86MonBrightnessUp" = brightness "up";
      "XF86MonBrightnessDown" = brightness "down";
      "XF86AudioPrev" = player "previous";
      "XF86AudioNext" = player "next";
      "XF86AudioPlay" = player "play-pause";

      "Mod+S" = {
        _props = {
          hotkey-overlay-title = "Cycle Night Shift Modes";
          allow-when-locked = true;
        };
        spawn = ["bash" "-c" "systemctl --user kill --signal SIGUSR1 wlsunset.service"];
      };

      # Casting
      "Mod+M" = {
        _props.hotkey-overlay-title = "Cast Focused Window";
        set-dynamic-cast-window = {};
      };
      "Mod+Comma" = {
        _props.hotkey-overlay-title = "Cast Focused Monitor";
        set-dynamic-cast-monitor = {};
      };
      "Mod+Period" = {
        _props.hotkey-overlay-title = "Clear Dynamic Cast";
        clear-dynamic-cast-target = {};
      };
      "Mod+O" = {
        _props = {
          repeat = false;
          hotkey-overlay-title = "Cast Current Output to Window";
        };
        spawn-sh = "${lib.getExe pkgs.wl-mirror} $(niri msg --json focused-output | ${lib.getExe pkgs.jq} -r .name)";
      };

      "Mod+Q".close-window = {};

      # Focus
      "Mod+Left" = nav "Focus window left" "left";
      "Mod+Down" = nav "Focus window below" "down";
      "Mod+Up" = nav "Focus window up" "up";
      "Mod+Right" = nav "Focus window right" "right";
      "Mod+H" = nav "Focus window left" "left";
      "Mod+J" = nav "Focus window below" "down";
      "Mod+K" = nav "Focus window up" "up";
      "Mod+L" = nav "Focus window right" "right";
      "Mod+Home".focus-column-first = {};
      "Mod+End".focus-column-last = {};

      # Move windows and columns
      "Mod+Ctrl+Left".move-column-left = {};
      "Mod+Ctrl+Down".move-window-down = {};
      "Mod+Ctrl+Up".move-window-up = {};
      "Mod+Ctrl+Right".move-column-right = {};
      "Mod+Ctrl+H".move-column-left = {};
      "Mod+Ctrl+J".move-window-down = {};
      "Mod+Ctrl+K".move-window-up = {};
      "Mod+Ctrl+L".move-column-right = {};
      "Mod+Ctrl+Home".move-column-to-first = {};
      "Mod+Ctrl+End".move-column-to-last = {};

      # Monitors
      "Mod+Shift+Left".focus-monitor-left = {};
      "Mod+Shift+Down".focus-monitor-down = {};
      "Mod+Shift+Up".focus-monitor-up = {};
      "Mod+Shift+Right".focus-monitor-right = {};
      "Mod+Shift+H".focus-monitor-left = {};
      "Mod+Shift+J".focus-monitor-down = {};
      "Mod+Shift+K".focus-monitor-up = {};
      "Mod+Shift+L".focus-monitor-right = {};
      "Mod+Shift+Ctrl+Left".move-column-to-monitor-left = {};
      "Mod+Shift+Ctrl+Down".move-column-to-monitor-down = {};
      "Mod+Shift+Ctrl+Up".move-column-to-monitor-up = {};
      "Mod+Shift+Ctrl+Right".move-column-to-monitor-right = {};
      "Mod+Shift+Ctrl+H".move-column-to-monitor-left = {};
      "Mod+Shift+Ctrl+J".move-column-to-monitor-down = {};
      "Mod+Shift+Ctrl+K".move-column-to-monitor-up = {};
      "Mod+Shift+Ctrl+L".move-column-to-monitor-right = {};

      # Workspaces
      "Mod+Page_Down".focus-workspace-down = {};
      "Mod+Page_Up".focus-workspace-up = {};
      "Mod+U".focus-workspace-down = {};
      "Mod+I".focus-workspace-up = {};
      "Mod+Ctrl+Page_Down".move-column-to-workspace-down = {};
      "Mod+Ctrl+Page_Up".move-column-to-workspace-up = {};
      "Mod+Ctrl+U".move-column-to-workspace-down = {};
      "Mod+Ctrl+I".move-column-to-workspace-up = {};
      "Mod+Shift+Page_Down".move-workspace-down = {};
      "Mod+Shift+Page_Up".move-workspace-up = {};
      "Mod+Shift+U".move-workspace-down = {};
      "Mod+Shift+I".move-workspace-up = {};

      # Mouse wheel; direction follows the natural-scroll setting.
      "Mod+WheelScrollDown" = cooldown {focus-workspace-down = {};};
      "Mod+WheelScrollUp" = cooldown {focus-workspace-up = {};};
      "Mod+Ctrl+WheelScrollDown" = cooldown {move-column-to-workspace-down = {};};
      "Mod+Ctrl+WheelScrollUp" = cooldown {move-column-to-workspace-up = {};};
      "Mod+WheelScrollRight".focus-column-right = {};
      "Mod+WheelScrollLeft".focus-column-left = {};
      "Mod+Ctrl+WheelScrollRight".move-column-right = {};
      "Mod+Ctrl+WheelScrollLeft".move-column-left = {};
      # Shift scrolls horizontally, as it does in most applications.
      "Mod+Shift+WheelScrollDown".focus-column-right = {};
      "Mod+Shift+WheelScrollUp".focus-column-left = {};
      "Mod+Ctrl+Shift+WheelScrollDown".move-column-right = {};
      "Mod+Ctrl+Shift+WheelScrollUp".move-column-left = {};

      # Move the focused window in and out of a column.
      "Mod+BracketLeft".consume-or-expel-window-left = {};
      "Mod+BracketRight".consume-or-expel-window-right = {};

      # Sizing
      "Mod+R".switch-preset-column-width = {};
      "Mod+Shift+R".switch-preset-window-height = {};
      "Mod+Ctrl+R".reset-window-height = {};
      "Mod+F".spawn = ["nfsm-cli" "maximize"];
      "Mod+Alt+F".maximize-column = {};
      "Mod+Shift+F".spawn = "nfsm-cli";
      # Fill the space not taken up by other fully visible columns.
      "Mod+Ctrl+F".expand-column-to-available-width = {};
      "Mod+C".center-column = {};
      "Mod+Minus".set-column-width = "-10%";
      "Mod+Equal".set-column-width = "+10%";
      "Mod+Shift+Minus".set-window-height = "-10%";
      "Mod+Shift+Equal".set-window-height = "+10%";

      # Floating and tabs
      "Mod+V".toggle-window-floating = {};
      "Mod+Shift+V".switch-focus-between-floating-and-tiling = {};
      "Mod+W".toggle-column-tabbed-display = {};

      # Screenshots
      "Print".screenshot = {};
      "Ctrl+Print".screenshot-screen = {};
      "Alt+Print".screenshot-window = {};
      "Mod+Print" = titled "Screenshot + Annotate" (lib.getExe pkgs.screenshot-annotate);
      "Mod+Shift+Print" = titled "Screenshot OCR to Clipboard" (lib.getExe pkgs.screenshot-ocr);

      # Escape hatch for apps that inhibit shortcuts, such as remote desktops.
      "Mod+Escape" = {
        _props.allow-inhibiting = false;
        toggle-keyboard-shortcuts-inhibit = {};
      };

      # Session; quitting asks for confirmation, and any input turns the monitors back on.
      "Mod+Shift+E".quit = {};
      "Ctrl+Alt+Delete".quit = {};
      "Mod+Shift+P".power-off-monitors = {};
    }
    // workspaceBinds;
}
