# meta.description = "Developer tooling and language servers"
{
  config,
  lib,
  pkgs,
  ...
}: {
  home = {
    packages = with pkgs; [
      nixd
      rust-analyzer
      texlab
      clang-tools
      bear
      lldb
      nix-output-monitor
      nixpkgs-review
      caligula
      nix-fast-build
      dix
      git-filter-repo
      gh-dash
    ];
  };

  programs = {
    claude-code = {
      enable = true;
      context = ./claude-code.md;
      settings = {
        attribution = {
          commit = "";
          pr = "";
        };
        tui = "fullscreen";
        showThinkingSummaries = true;
        agentPushNotifEnabled = true;
      };
    };
    gitui.enable = true;
    cargo = {
      enable = true;
      package = null; # Only manage config
      cargoHome = ".cargo";
      settings = {
        build = {
          target-dir = "${config.home.homeDirectory}/${config.programs.cargo.cargoHome}/target";
        };
      };
    };
    opencode = {
      enable = true;
      # stylix still themes via tui.json, which OpenCode 2 ignores; set it in cli.json instead.
      tui = lib.mkForce {};
      cli.theme.name = "stylix";
      settings = {
        provider = {
          laptop = {
            name = "Morpheus";
            npm = "@ai-sdk/openai-compatible";
            options = {
              baseURL = "https://llama.lyndeno.ca/v1";
              apiKey = "none";
            };
            models = {
              "ornith-1.0-9b" = {
                name = "ornith-1.0-9b";
                tool_call = true;
                temperature = true;
                limit = {
                  context = 65536;
                  output = 16384;
                };
              };
              "qwen3.6-35b-a3b" = {
                name = "qwen3.6-35b-a3b";
                tool_call = true;
                temperature = true;
                limit = {
                  context = 131072;
                  output = 16384;
                };
              };
              "qwen3.8-flash-next" = {
                name = "qwen3.8-flash-next";
                tool_call = true;
                temperature = true;
                limit = {
                  context = 65536;
                  output = 16384;
                };
              };
            };
          };
        };
      };
    };
    git = {
      enable = true;
      package = pkgs.gitFull;
      settings = {
        pull.rebase = false;
        push.autoSetupRemote = true;
      };
      ignores = [
        "result"
        "result-*"
        ".direnv/"
        ".envrc"
        ".vscode/"
        ".claude/"
      ];
    };
    delta = {
      enable = true;
      enableGitIntegration = true;
      options = {
        side-by-side = true;
        line-numbers = true;
      };
    };
    direnv = {
      enable = true;
      nix-direnv.enable = true;
    };
    gh = {
      enable = true;
      settings = {
        git_protocol = "ssh";
      };
    };
  };
}
