# meta.description = "llama-swap: on-demand model swapping in front of llama.cpp (Vulkan)"
{
  pkgs,
  lib,
  config,
  ...
}: let
  # Vulkan backend drives the RX 6700 XT without the ROCm gfx-override dance.
  llama-cpp = pkgs.llama-cpp.override {vulkanSupport = true;};
  llama-server = lib.getExe' llama-cpp "llama-server";
  # llama-swap tokenises cmd on spaces only, so it must be a single line
  # (a multi-line string leaves embedded newlines that mangle argv and the
  # child exits before it can even print). \${PORT} is filled in by llama-swap.
  mkCmd = args: lib.concatStringsSep " " ([llama-server "--port" "\${PORT}"] ++ args);
in {
  services = {
    llama-swap = {
      enable = true;
      listenAddress = "0.0.0.0";
      # 8080 is atticd on this host.
      port = 8091;
      settings = {
        # First load of an uncached model downloads several GB; allow for it.
        healthCheckTimeout = 1800;
        # Only one GPU model is resident at a time (see the gpu group below), so
        # they never have to co-exist in the 12 GB card.
        models = {
          # Agentic coding model (Qwen 3.5 based), Q5_K_M (~6.5 GB). q8_0 KV
          # cache + flash attention -> 64K ctx fits the card (~9 GB used).
          # ttl frees the card an hour after the last request (long enough not
          # to reload mid coding session).
          "ornith-1.0-9b" = {
            cmd = mkCmd [
              "--hf-repo ornith-ai/Ornith-1.0-9B-GGUF"
              "--hf-file ornith-1.0-9b-Q5_K_M.gguf"
              "-ngl 99 -fa on"
              "--cache-type-k q8_0 --cache-type-v q8_0"
              "-c 65536 --no-webui"
            ];
            ttl = 3600;
          };

          # Small summariser for the phone (Gemma 4 E4B, QAT Q4_K_XL, ~4.2 GB).
          # Gemma 4 has no dense 4B; E4B is the ~4B-effective edge variant.
          # ttl unloads it after 5 min idle so it hands VRAM back to Ornith.
          "gemma-4-e4b" = {
            cmd = mkCmd [
              "--hf-repo unsloth/gemma-4-E4B-it-qat-GGUF"
              "--hf-file gemma-4-E4B-it-qat-UD-Q4_K_XL.gguf"
              "-ngl 99 -fa on"
              "-c 16384 --no-webui"
            ];
            ttl = 300;
            # Thinking off unless a request asks for it ("?" = set if undefined);
            # it otherwise spends ~6x the tokens on a short summary.
            filters.setParams."reasoning_effort?" = "none";
          };

          # Gemma 4 12B dense, QAT Q4_K_XL (~6.7 GB), fully on the card. Only 8 of
          # 48 layers are global attention (1 KV head), so 64K ctx is ~1.3 GB.
          "gemma-4-12b" = {
            cmd = mkCmd [
              "--hf-repo unsloth/gemma-4-12B-it-qat-GGUF"
              "--hf-file gemma-4-12B-it-qat-UD-Q4_K_XL.gguf"
              "-ngl 99 -fa on"
              "-c 65536 --no-webui"
            ];
            ttl = 600;
            # Same running model with thinking off, for clients like Feeder that
            # cannot send request options themselves.
            filters.setParamsByID."gemma-4-12b:nothink".reasoning_effort = "none";
          };

          # Qwen3.6 35B-A3B MoE, UD-Q4_K_XL (~23 GB). -ngl/--n-cpu-moe are left
          # unset so --fit (on by default) keeps what overflows the card in RAM.
          # Only 1 in 4 layers has a KV cache, so 128K ctx is ~1.4 GB at q8_0.
          # The MTP build drafts tokens with its own heads; MTP needs -np 1.
          "qwen3.6-35b-a3b" = {
            cmd = mkCmd [
              "-hf unsloth/Qwen3.6-35B-A3B-MTP-GGUF:UD-Q4_K_XL"
              "--spec-type draft-mtp --spec-draft-n-max 2 -np 1"
              "--no-mmproj -fa on --load-mode none"
              "--cache-type-k q8_0 --cache-type-v q8_0"
              "-c 131072 --no-webui"
            ];
            ttl = 3600;
          };

          # Qwen3.8-Flash-Next, UD-IQ4_XS (~94 GB in 4 shards, -hf fetches all).
          # Most experts live in system RAM via --fit; mmap lets the 29 GB
          # n-gram table page in from disk. Short ttl so it doesn't hold ~70 GB.
          "qwen3.8-flash-next" = {
            cmd = mkCmd [
              "-hf unsloth/Qwen3.8-Flash-Next-GGUF:UD-IQ4_XS"
              "--no-mmproj -fa on"
              "--cache-type-k q8_0 --cache-type-v q8_0"
              "-c 65536 --no-webui"
            ];
            ttl = 600;
          };

          # Embeddings for the paperless RAG index. -dev none keeps it entirely
          # on the CPU (no VRAM, no op offload); llama.cpp's default thread count
          # is one per physical core. Big batches so a 1024-token chunk fits.
          "qwen3-embedding-0.6b" = {
            cmd = mkCmd [
              "--hf-repo Qwen/Qwen3-Embedding-0.6B-GGUF"
              "--hf-file Qwen3-Embedding-0.6B-Q8_0.gguf"
              "--embedding --pooling last -b 8192 -ub 8192"
              "-dev none --no-webui"
            ];
            ttl = 600;
          };
        };

        # GPU models replace each other as before; the CPU embedder loads and
        # unloads on its own without stopping whichever GPU model is running.
        routing.router.settings.groups = {
          gpu = {
            swap = true;
            exclusive = false;
            members = [
              "ornith-1.0-9b"
              "gemma-4-e4b"
              "gemma-4-12b"
              "qwen3.6-35b-a3b"
              "qwen3.8-flash-next"
            ];
          };
          embed = {
            swap = false;
            exclusive = false;
            members = ["qwen3-embedding-0.6b"];
          };
        };
      };
    };

    localProxy.subDomains.llama = {
      inherit (config.services.llama-swap) port;
    };
  };

  systemd.services.llama-swap.serviceConfig = {
    # Vulkan needs the render node (/dev/dri/renderD*) and video devices; the
    # spawned llama-server children inherit these.
    SupplementaryGroups = ["render" "video"];
    # Persist downloaded weights on the encrypted ZFS dataset (mounted at
    # /var/lib/private/llama-swap via disko) instead of a throwaway dir.
    StateDirectory = "llama-swap";
    Environment = ["LLAMA_CACHE=/var/lib/llama-swap"];
  };
}
