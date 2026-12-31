# meta.description = "Dux Modular Shell user config, themed by Stylix"
{inputs, ...}: {
  config,
  lib,
  ...
}: {
  imports = [
    inputs.dux-shell.homeModules.dank-material-shell
    inputs.dux-calendar.homeModules.dank-calendar
    inputs.dux-plugin-registry.homeModules.default
  ];

  programs = {
    dank-material-shell = {
      enable = true;
      systemd.enable = true;

      # Stylix does the theming, iwd/networkd the networking and Dux Calendar
      # the events.
      enableDynamicTheming = false;
      enableVPN = false;
      enableCalendarEvents = false;

      plugins.dankKDEConnect.enable = true;
      managePluginSettings = true;

      settings = let
        suspendThenHibernate = 2;
      in {
        calendarBackend = "dankcal";

        blurEnabled = true;

        # The default bar plus Phone Connect.
        barConfigs = [
          {
            id = "default";
            name = "Main Bar";
            enabled = true;
            position = 0;
            screenPreferences = ["all"];
            showOnLastDisplay = true;
            followInterfaceStyle = true;
            widgetFollowInterfaceStyle = true;
            leftWidgets = ["launcherButton" "workspaceSwitcher" "focusedWindow"];
            centerWidgets = ["music" "clock" "weather"];
            rightWidgets = [
              "systemTray"
              "clipboard"
              {
                id = "sysmon";
                enabled = true;
                metrics = [
                  {
                    device = "cpu";
                    vals = ["usage"];
                  }
                  {
                    device = "memory";
                    vals = ["used"];
                  }
                ];
                separator = "separate";
              }
              "dankKDEConnect"
              "notificationButton"
              "battery"
              "controlCenterButton"
            ];
          }
        ];

        # Same timings as swayidle in the wlroots module.
        lockBeforeSuspend = true;
        acLockTimeout = 300;
        acMonitorTimeout = 305;
        acPostLockMonitorTimeout = 5;
        batteryLockTimeout = 300;
        batteryMonitorTimeout = 305;
        batteryPostLockMonitorTimeout = 5;
        batterySuspendTimeout = 900;
        batterySuspendBehavior = suspendThenHibernate;
      };
    };

    dank-calendar = {
      enable = true;
      systemd.enable = true;
    };

    niri.includeFiles = lib.mkAfter [./niri.kdl];

    waybar.enable = lib.mkForce false;
  };

  # A managed session.json is read-only, which would stop night mode and other
  # runtime state from persisting. Point the shell at this path once instead.
  stylix.targets.dank-material-shell.image.enable = false;
  xdg.dataFile."backgrounds/stylix.jpg".source = config.stylix.image;

  services = {
    awww.enable = lib.mkForce false;
    batsignal.enable = lib.mkForce false;
    cliphist.enable = lib.mkForce false;
    hyprpaper.enable = lib.mkForce false;
    kdeconnect.enable = true;
    mako.enable = lib.mkForce false;
    swayidle.enable = lib.mkForce false;
    wlsunset.enable = lib.mkForce false;
    wob.enable = lib.mkForce false;
  };

  systemd.user.services = {
    awww-client.Install.WantedBy = lib.mkForce [];
    # Keep the shell from writing its own GTK, Qt and terminal themes.
    dms.Service.Environment = ["DMS_DISABLE_MATUGEN=1"];
  };
}
