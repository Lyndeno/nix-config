# Boots the niri desktop in a VM and takes the README screenshot. Hydra builds it
# and modules/nixos/readme-screenshot publishes the latest one from master.
{
  flake,
  inputs,
  pkgs,
  ...
}: let
  user = "lsanche";

  # Generated so that waybar's media title and visualiser have something to show.
  track = pkgs.runCommand "pink-noise.flac" {nativeBuildInputs = [pkgs.ffmpeg-headless];} ''
    ffmpeg -f lavfi -i anoisesrc=color=pink:amplitude=0.25:duration=60:seed=1 \
      -metadata artist=FFmpeg -metadata title="Pink Noise" $out
  '';

  test = pkgs.testers.nixosTest {
    name = "niri-screenshot";

    nodes.machine = {
      config,
      lib,
      ...
    }: let
      # Runs inside niri, so it sees niri's own WAYLAND_DISPLAY. awww stands in for
      # hyprpaper, which needs a GPU.
      startSession = pkgs.writeShellScript "start-session" ''
        # Same as niri-session.
        systemctl --user import-environment
        dbus-update-activation-environment --all
        systemctl --user start niri-nested.target
        ${lib.getExe' pkgs.awww "awww-daemon"} --no-cache &
        until ${lib.getExe pkgs.awww} img --transition-type none ${pkgs.wallpaper}; do sleep 1; done
        wait
      '';
    in {
      imports = with flake.nixosModules; [
        inputs.home-manager.nixosModules.default
        common
        desktop
        niri
        stylix
      ];

      # niri refuses to drive a display without a GPU, but renders in software
      # when nested in another compositor.
      services = {
        displayManager.gdm.enable = lib.mkForce false;
        cage = {
          enable = true;
          inherit user;
          environment.WLR_RENDERER = "pixman";
          extraArguments = ["-d"];
          program = pkgs.writeShellScript "niri-nested" ''
            . /etc/profile
            cd
            export XDG_CURRENT_DESKTOP=niri XDG_SESSION_TYPE=wayland
            exec ${lib.getExe config.programs.niri.package} -- ${startSession}
          '';
        };
      };
      systemd = {
        services.cage-tty1.after = ["home-manager-${user}.service"];
        user.targets.niri-nested = {
          bindsTo = ["graphical-session.target"];
          before = ["graphical-session.target"];
          wants = ["graphical-session-pre.target"];
          after = ["graphical-session-pre.target"];
        };
      };

      boot = {
        consoleLogLevel = lib.mkForce 7;
        plymouth.enable = lib.mkForce false;
      };
      specialisation = lib.mkForce {};

      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        users.${user} = {
          imports = with flake.homeModules; [
            lsanche
            alacritty
            firefox
            niri
            shell
          ];
          # From modules/home/desktop, which is too large to include here.
          stylix.targets = {
            swaylock.image.enable = false;
            waybar.font = "sansSerif";
          };
          services = {
            batsignal.enable = lib.mkForce false;
            hyprpaper.enable = lib.mkForce false;
            swayidle.enable = lib.mkForce false;
            wlsunset.enable = lib.mkForce false;
            # The maximum, so it is still up for the screenshot.
            wob.settings."".timeout = 10000;
          };
          # Only what shows; 1Password would open a welcome tab on first run.
          programs.firefox.profiles.${user}.extensions.packages =
            lib.mkForce (with pkgs.firefox-addons; [firefox-color ublock-origin]);
          xdg.userDirs = {
            enable = true;
            createDirectories = true;
            setSessionVariables = false;
          };
          home.stateVersion = "26.11";
        };
      };

      virtualisation = {
        cores = 4;
        memorySize = 6144;
        diskSize = 4096;
        qemu.options = [
          "-vga none -device virtio-gpu-pci,xres=1920,yres=1080"
          "-audiodev none,id=audio -device intel-hda -device hda-duplex,audiodev=audio"
        ];
      };

      system.stateVersion = "26.11";
    };

    testScript = ''
      import json
      from datetime import timedelta

      def niri(args):
          return machine.succeed(f"NIRI_SOCKET=$(echo /run/user/1000/niri.*.sock) niri msg {args}")

      def open_window(app_id, command, width, height, x, y):
          niri(f"action spawn -- {command}")

          def find(_):
              windows = json.loads(niri("--json windows"))
              return next((w for w in windows if w["app_id"] == app_id), None)

          with machine.nested(f"waiting for {app_id}"):
              retry(lambda last: find(last) is not None, timeout=timedelta(minutes=3))
          window = find(True)
          id = window["id"]
          if not window["is_floating"]:
              niri(f"action move-window-to-floating --id {id}")
          niri(f"action set-window-width --id {id} {width}")
          niri(f"action set-window-height --id {id} {height}")
          niri(f"action move-floating-window --id {id} -x {x} -y {y}")

      machine.wait_for_unit("cage-tty1.service")
      machine.wait_for_file("/run/user/1000/niri.*.sock")
      machine.wait_until_succeeds("pgrep -u ${user} waybar")

      niri("action spawn -- mpv --no-video --loop-file ${track}")
      machine.wait_until_succeeds(
          "runuser -u ${user} -- env DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"
          " ${pkgs.lib.getExe pkgs.playerctl} status | grep Playing",
          timeout=timedelta(minutes=2),
      )

      open_window("firefox", "firefox file://${pkgs.nix.doc}/share/doc/nix/manual/introduction.html", 1000, 640, 60, 60)
      open_window("org.gnome.Nautilus", "nautilus --new-window", 860, 520, 1000, 480)
      open_window("Alacritty", "alacritty", 760, 400, 620, 330)

      # Let the pages load and the animations settle.
      machine.sleep(20)
      machine.send_chars("ironfetch\n")
      machine.sleep(15)
      niri('action spawn -- ${pkgs.lib.getExe pkgs.libnotify} "Screenshot" "Taken in a NixOS VM"')
      for _ in range(3):
          machine.send_key("volumeup")
      machine.sleep(5)
      machine.screenshot("screenshot")
    '';
  };
in
  pkgs.runCommand "niri-screenshot" {
    passthru = {inherit test;};
    meta.description = "Screenshot of the niri desktop for the README, taken in a VM";
    meta.platforms = ["x86_64-linux"];
  } ''
    mkdir -p $out/nix-support
    cp ${test}/screenshot.png $out/
    # Lists the picture as a download on the Hydra build page.
    echo "file png $out/screenshot.png" > $out/nix-support/hydra-build-products
  ''
