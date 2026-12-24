# meta.description = "Paperless-ngx document management with a Samba consumption share"
{config, ...}: {
  # PAPERLESS_SOCIALACCOUNT_PROVIDERS, which embeds the same client secret as kanidm_paperless.age.
  age.secrets.paperless-oidc = {
    file = ../../../secrets/${config.networking.hostName}/paperless_oidc.age;
    owner = "paperless";
  };

  services = {
    paperless = {
      enable = true;
      environmentFile = config.age.secrets.paperless-oidc.path;
      database.createLocally = true;
      settings = {
        PAPERLESS_URL = "https://paperless.${config.networking.domain}";
        PAPERLESS_CONSUMER_ENABLE_COLLATE_DOUBLE_SIDED = true;
        PAPERLESS_CONSUMER_RECURSIVE = true;
        PAPERLESS_CONSUMER_ENABLE_BARCODES = true;

        # Suggestions and chat go to Gemma 4 12B on the local llama-swap, and the
        # RAG index embeds through its CPU-only Qwen3 embedder. Embedding inside
        # paperless would be stuck on one core by openMPThreadingWorkaround.
        PAPERLESS_AI_ENABLED = true;
        PAPERLESS_AI_LLM_BACKEND = "openai-like";
        PAPERLESS_AI_LLM_ENDPOINT = "http://127.0.0.1:${toString config.services.llama-swap.port}/v1";
        PAPERLESS_AI_LLM_MODEL = "gemma-4-12b";
        # Gemma otherwise reasons for thousands of tokens and hits the timeout.
        PAPERLESS_AI_LLM_EXTRA_PARAMS = builtins.toJSON {reasoning_effort = "none";};
        PAPERLESS_AI_LLM_CONTEXT_SIZE = 16384;
        # Allows for llama-swap loading the model when another one is resident.
        PAPERLESS_AI_LLM_REQUEST_TIMEOUT = 300;
        PAPERLESS_AI_LLM_EMBEDDING_BACKEND = "openai-like";
        PAPERLESS_AI_LLM_EMBEDDING_MODEL = "qwen3-embedding-0.6b";

        PAPERLESS_APPS = "allauth.socialaccount.providers.openid_connect";
        # /accounts/login/?loggedout=1 still shows the password form.
        PAPERLESS_REDIRECT_LOGIN_TO_SSO = true;
        PAPERLESS_SOCIAL_ACCOUNT_SYNC_GROUPS_CLAIM = "paperless_roles";
        # Checked on every SSO login: leaving paperless_admins revokes superuser.
        PAPERLESS_SOCIAL_ACCOUNT_SYNC_SUPERUSER_GROUP = "admin";
      };
      consumptionDirIsPublic = true;
      configureTika = true;
    };

    gotenberg.port = 3005;

    samba = {
      enable = true;
      openFirewall = true;
      settings = {
        global = {
          security = "user";
        };
        paperless = {
          path = config.services.paperless.consumptionDir;
          browseable = "yes";
          "read only" = "no";
          "guest ok" = "yes";
          "create mask" = "0644";
          "directory mask" = "0755";
          "force user" = "paperless";
          "force group" = "paperless";
        };
      };
    };

    sso.apps.paperless = {
      displayName = "Paperless";
      icon = "${config.services.paperless.package}/lib/paperless-ngx/static/frontend/en-US/icon-512.png";
      callbacks = ["/accounts/oidc/kanidm/login/callback/"];
      landing = "/accounts/oidc/kanidm/login/";
      adminRole.claim = "paperless_roles";
    };

    localProxy.subDomains.paperless = {
      extraConfig = {
        proxyWebsockets = true;
        extraConfig = ''
          add_header Referrer-Policy "strict-origin-when-cross-origin";
        '';
      };
    };
  };
}
