# meta.description = "Server hardening: watchdog, no suspend, headless smartd mail alerts"
{
  config,
  inputs,
  ...
}: {
  imports = [
    inputs.self.nixosModules.msmtp
  ];
  systemd = {
    network.wait-online.enable = true;
    # Warnings raised at boot are lost if smartd starts before DNS works.
    services.smartd = {
      wants = ["network-online.target"];
      after = ["network-online.target" "nss-lookup.target"];
    };
    settings.Manager = {
      RuntimeWatchdogSec = "60s";
    };
    sleep.settings.Sleep = {
      AllowSuspend = false;
      AllowHibernation = false;
      AllowSuspendThenHibernate = false;
      AllowHybridSleep = false;
    };
  };

  networking.firewall.logRefusedConnections = false;

  services = {
    # May not be on a server but just in case
    displayManager.gdm.autoSuspend = false;
    # Keep cats from shutting down
    logind.settings.Login.HandlePowerKey = "ignore";
    # Headless notifications
    smartd = {
      enable = true;
      notifications.mail = {
        sender = "${config.networking.hostName}@${config.networking.domain}";
        recipient = "lsanche@lyndeno.ca";
        enable = true;
      };
      # Warn on newly reallocated sectors. Short self-tests run Sundays at 2AM;
      # long ones start on the 5th at 4AM, one drive per day.
      defaults.monitored = "-a -R 5! -s (S/../../7/02|L/../05/./04:024)";
    };
    tailscale.useRoutingFeatures = "both";
  };
}
