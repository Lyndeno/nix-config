# meta.description = "Laptop power management: suspend-then-hibernate, iwd, geolocated timezone"
{flake, ...}: {lib, ...}: {
  imports = [
    flake.nixosModules.wireless
  ];

  systemd = {
    sleep.settings.Sleep = {
      HibernateDelaySec = "2h";
    };

    # Skip unattended nix maintenance while on battery; the timers will run
    # the next time the job fires on AC. (Borg already gates on AC per-host.)
    services = {
      nix-gc.unitConfig.ConditionACPower = true;
      nix-optimise.unitConfig.ConditionACPower = true;
    };
  };

  services = {
    upower.criticalPowerAction = "Hibernate";
    logind.settings.Login.HandleLidSwitch = "suspend-then-hibernate";
    automatic-timezoned.enable = true;
    geoclue2.geoProviderUrl = "https://api.beacondb.net/v1/geolocate";
  };

  # GeoClue 2.8 disables its IP source unless [ip] sets a method, and the
  # nixpkgs module doesn't emit one. ichnaea reuses the wifi source's URL.
  environment.etc."geoclue/geoclue.conf".text = lib.mkAfter ''
    [ip]
    enable=true
    method=ichnaea
  '';
}
