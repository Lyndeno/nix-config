# meta.description = "Hydra continuous-integration server"
{
  config,
  pkgs,
  ...
}: let
  narCache = "/var/cache/hydra/nar-cache";
  hydraPlugins = pkgs.runCommand "hydra-plugins" {} ''
    mkdir -p $out/Hydra/Plugin
    cp ${./GithubRollupStatus.pm} $out/Hydra/Plugin/GithubRollupStatus.pm
  '';
  pluginEnv = {PERL5LIB = "${hydraPlugins}";};
in {
  age.secrets = {
    hydra = {
      file = ../../../secrets/${config.networking.hostName}/hydra.age;
      owner = "hydra-www";
      group = "hydra";
      mode = "0440";
    };
    nix-tokens = {
      file = ../../../secrets/${config.networking.hostName}/nix_tokens.age;
      owner = "hydra";
      group = "wheel";
      mode = "0440";
    };
  };

  nix = {
    settings = {
      allowed-uris = [
        "github:"
        "git+https://github.com/"
        "git+ssh://github.com/"
        "https://devimages-cdn.apple.com/"
      ];
      system-features = [
        "kvm"
        "nixos-test"
        "big-parallel"
        "benchmark"
        "gccarch-znver3"
        "gccarch-skylake"
      ];
    };
    extraOptions = ''
      !include ${config.age.secrets.nix-tokens.path}
    '';
  };

  systemd.tmpfiles.rules = [
    "d /var/cache/hydra 0755 hydra-www hydra - -"
    "d ${narCache} 0755 hydra-www hydra 1d -"
  ];

  services = {
    # The queue runner only dispatches to builders connected over gRPC, so this
    # host builds through a local agent. Systems and features come from Nix.
    hydra-builder = {
      enable = true;
      queueRunnerAddr = "http://[::1]:${toString config.services.hydra.queueRunner.grpc.port}";
      settings.maxJobs = 32;
    };

    hydra = {
      enable = true;
      hydraURL = "https://hydra.${config.networking.domain}";
      notificationSender = "hydra@${config.networking.hostName}";
      useSubstitutes = true;
      # The queue runner's REST socket defaults to 8080, which is atticd here.
      queueRunner.rest.port = 8082;
      # A NixOS host alone needs ~4 GiB to evaluate; the default budget is 4096 MiB.
      evaluatorSettings.evaluator_max_memory_size = 8192;
      extraConfig = ''
        Include ${config.age.secrets.hydra.path}

        #Disable this until we figure out jobset race condition
        #server_store_uri = https://cache.lyndeno.ca/main?local-nar-cache=${narCache}
        binary_cache_public_uri = https://cache.lyndeno.ca/main

        <githubstatus>
          #jobs = test:pr:build
          ## This example will match all jobs
          jobs = .*
          excludeBuildFromContext = 1
          useShortContext = 1
        </githubstatus>

        <githubrollup>
          jobsets = .*
          context = ci/hydra:nix-config
          inputs = src
        </githubrollup>

        <oidc>
          <provider kanidm>
            display_name = "Kanidm"
            discovery_url = "${config.services.sso.apps.hydra.endpoints.discovery}"
            client_id = "hydra"
            client_secret_file = "${config.age.secrets.kanidm-hydra.path}"
          </provider>
        </oidc>
      '';
    };

    sso.apps.hydra = {
      displayName = "Hydra";
      icon = "${pkgs.nixos-icons}/share/icons/hicolor/scalable/apps/nix-snowflake.svg";
      callbacks = ["/oidc-callback/kanidm"];
      landing = "/oidc-redirect/kanidm";
      shortUsername = false;
      adminRole.claim = "hydra_roles";
    };

    localProxy.subDomains.hydra = {
      inherit (config.services.hydra) port;
      extraConfig.extraConfig = ''
        proxy_set_header Host $host;
        proxy_redirect http:// https://;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-Port 443;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;
      '';
    };
  };

  # Sideload the GithubRollupStatus plugin via PERL5LIB on every Hydra service
  # that may dispatch its hooks (notify handles evalAdded + buildFinished;
  # queue-runner handles buildStarted; server is defensive).
  systemd.services = {
    hydra-server.environment = pluginEnv;
    hydra-queue-runner.environment = pluginEnv;
    hydra-evaluator.environment = pluginEnv;
    hydra-notify.environment = pluginEnv;
  };
}
