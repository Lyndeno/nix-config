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

  titled = title: action: {_props.hotkey-overlay-title = title;} // action;
  # Works even when the session is locked.
  locked = action: {_props.allow-when-locked = true;} // action;
  # Limits how fast the wheel scrolls through workspaces.
  cooldown = action: {_props.cooldown-ms = 150;} // action;

  volume = arg: locked {spawn = [(lib.getExe pkgs.wob-volume) arg];};
  brightness = arg: locked {spawn = [(lib.getExe pkgs.wob-brightness) arg];};
  player = arg: locked {spawn = [(lib.getExe pkgs.playerctl) arg];};
  menu = name: cmd: titled "${name} Menu" {spawn = [cmd "--launcher" "fuzzel"];};
  nav = dir: titled "Focus window ${dir}" {spawn = [(lib.getExe pkgs.vim-niri-nav) dir];};
  # Columns move sideways, and windows move up and down within them.
  move = dir: {
    "move-${
      if lib.elem dir ["left" "right"]
      then "column"
      else "window"
    }-${dir}" = {};
  };
  # A niri action that ends in a direction.
  towards = name: dir: {"${name}-${dir}" = {};};
  focusMonitor = towards "focus-monitor";
  moveToMonitor = towards "move-column-to-monitor";
  focusWorkspace = towards "focus-workspace";
  moveToWorkspace = towards "move-column-to-workspace";
  moveWorkspace = towards "move-workspace";

  directions = {
    left = ["Left" "H"];
    down = ["Down" "J"];
    up = ["Up" "K"];
    right = ["Right" "L"];
  };
  workspaceDirections = {
    down = ["Page_Down" "U"];
    up = ["Page_Up" "I"];
  };
  # Wheel direction follows the natural-scroll setting.
  wheelWorkspaces = {
    down = ["WheelScrollDown"];
    up = ["WheelScrollUp"];
  };
  # Shift scrolls horizontally, as it does in most applications.
  wheelColumns = {
    left = ["WheelScrollLeft" "Shift+WheelScrollUp"];
    right = ["WheelScrollRight" "Shift+WheelScrollDown"];
  };
  # Binds the keys of every direction, held with the given modifiers.
  directional = directions: mods: action:
    lib.concatMapAttrs
    (dir: keys: lib.genAttrs' keys (key: lib.nameValuePair "${mods}+${key}" (action dir)))
    directions;
  # Lets binds name an action that takes no arguments as a plain string.
  expandActions = lib.mapAttrs (_: bind:
    if lib.isString bind
    then {${bind} = {};}
    else bind);
in {
  wayland.windowManager.niri.settings.binds =
    expandActions
    {
      # Mod is Super on a TTY, and Alt when niri runs in a window.
      "Mod+Shift+Slash" = "show-hotkey-overlay";

      # Programs
      "Mod+T".spawn = "alacritty";
      "Mod+D".spawn = "fuzzel";
      "Super+Alt+L".spawn = "lock-screen";
      "Mod+Slash".spawn = ["1password" "--quick-access"];
      "Mod+E" = titled "Open Email" {spawn = ["alacritty" "--class" "hover" "-e" "aerc"];};
      "Mod+Y" = titled "Clipboard History" {spawn = lib.getExe' pkgs.cliphist "cliphist-fuzzel-img";};
      "Mod+N" = menu "WiFi" "iwmenu";
      "Mod+B" = menu "Bluetooth" "bzmenu";
      "Mod+P" = menu "Sound" "pwmenu";
      "Mod+A" = titled "Webcam Picker" {spawn = "webcam-picker";};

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
      "Mod+M" = titled "Cast Focused Window" {set-dynamic-cast-window = {};};
      "Mod+Comma" = titled "Cast Focused Monitor" {set-dynamic-cast-monitor = {};};
      "Mod+Period" = titled "Clear Dynamic Cast" {clear-dynamic-cast-target = {};};
      "Mod+O" = {
        _props = {
          repeat = false;
          hotkey-overlay-title = "Cast Current Output to Window";
        };
        spawn-sh = "${lib.getExe pkgs.wl-mirror} $(niri msg --json focused-output | ${lib.getExe pkgs.jq} -r .name)";
      };

      "Mod+Q" = "close-window";

      # First and last column
      "Mod+Home" = "focus-column-first";
      "Mod+End" = "focus-column-last";
      "Mod+Ctrl+Home" = "move-column-to-first";
      "Mod+Ctrl+End" = "move-column-to-last";

      # Move the focused window in and out of a column.
      "Mod+BracketLeft" = "consume-or-expel-window-left";
      "Mod+BracketRight" = "consume-or-expel-window-right";

      # Sizing
      "Mod+R" = "switch-preset-column-width";
      "Mod+Shift+R" = "switch-preset-window-height";
      "Mod+Ctrl+R" = "reset-window-height";
      "Mod+F".spawn = ["nfsm-cli" "maximize"];
      "Mod+Alt+F" = "maximize-column";
      "Mod+Shift+F".spawn = "nfsm-cli";
      # Fill the space not taken up by other fully visible columns.
      "Mod+Ctrl+F" = "expand-column-to-available-width";
      "Mod+C" = "center-column";
      "Mod+Minus".set-column-width = "-10%";
      "Mod+Equal".set-column-width = "+10%";
      "Mod+Shift+Minus".set-window-height = "-10%";
      "Mod+Shift+Equal".set-window-height = "+10%";

      # Floating and tabs
      "Mod+V" = "toggle-window-floating";
      "Mod+Shift+V" = "switch-focus-between-floating-and-tiling";
      "Mod+W" = "toggle-column-tabbed-display";

      # Screenshots
      "Print" = "screenshot";
      "Ctrl+Print" = "screenshot-screen";
      "Alt+Print" = "screenshot-window";
      "Mod+Print" = titled "Screenshot + Annotate" {spawn = lib.getExe pkgs.screenshot-annotate;};
      "Mod+Shift+Print" = titled "Screenshot OCR to Clipboard" {spawn = lib.getExe pkgs.screenshot-ocr;};

      # Escape hatch for apps that inhibit shortcuts, such as remote desktops.
      "Mod+Escape" = {
        _props.allow-inhibiting = false;
        toggle-keyboard-shortcuts-inhibit = {};
      };

      # Session; quitting asks for confirmation, and any input turns the monitors back on.
      "Mod+Shift+E" = "quit";
      "Ctrl+Alt+Delete" = "quit";
      "Mod+Shift+P" = "power-off-monitors";
    }
    // directional directions "Mod" nav
    // directional directions "Mod+Ctrl" move
    // directional directions "Mod+Shift" focusMonitor
    // directional directions "Mod+Shift+Ctrl" moveToMonitor
    // directional workspaceDirections "Mod" focusWorkspace
    // directional workspaceDirections "Mod+Ctrl" moveToWorkspace
    // directional workspaceDirections "Mod+Shift" moveWorkspace
    // directional wheelWorkspaces "Mod" (dir: cooldown (focusWorkspace dir))
    // directional wheelWorkspaces "Mod+Ctrl" (dir: cooldown (moveToWorkspace dir))
    // directional wheelColumns "Mod" nav
    // directional wheelColumns "Mod+Ctrl" move
    // workspaceBinds;
}
