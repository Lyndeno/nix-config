{
  wayland.windowManager.niri.settings = {
    spawn-at-startup = ["1password" "--silent"];

    # Ask clients to omit their client-side decorations. Restart apps after changing this.
    prefer-no-csd = {};

    # Formatted with strftime(3).
    screenshot-path = "~/Pictures/Screenshots/Screenshot from %Y-%m-%d %H-%M-%S.png";
  };
}
