# https://github.com/YaLTeR/niri/wiki/Configuration:-Input
{
  wayland.windowManager.niri.settings.input = {
    touchpad = {
      tap = {};
      natural-scroll = {};
    };

    # 0% limits this to windows already fully on screen.
    focus-follows-mouse._props.max-scroll-amount = "0%";
  };
}
