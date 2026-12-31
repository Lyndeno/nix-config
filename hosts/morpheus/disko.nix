{
  disko.devices = {
    disk = {
      mirror_a = {
        type = "disk";
        device = "/dev/disk/by-id/nvme-WD_BLACK_SN770_2TB_23037F460708";
        content = {
          type = "gpt";
          partitions = {
            zfs = {
              size = "100%";
              content = {
                type = "zfs";
                pool = "fastmirror";
              };
            };
          };
        };
      };
      mirror_b = {
        type = "disk";
        device = "/dev/disk/by-id/nvme-WD_BLACK_SN770_2TB_223903800825";
        content = {
          type = "gpt";
          partitions = {
            zfs = {
              size = "100%";
              content = {
                type = "zfs";
                pool = "fastmirror";
              };
            };
          };
        };
      };
    };
    zpool = {
      fastmirror = {
        type = "zpool";
        mode = "mirror";
        # Workaround: cannot import 'zroot': I/O error in disko tests
        #options.cachefile = "none";
        options.ashift = "12";
        rootFsOptions = {
          compression = "zstd";
          "com.sun:auto-snapshot" = "false";
        };
        mountpoint = null;

        datasets = {
          encrypt = {
            type = "zfs_fs";
            options = {
              mountpoint = "none";
              compression = "zstd";
              encryption = "aes-256-gcm";
              keyformat = "passphrase";
              keylocation = "file:///fastmirror_key";
            };
            # use this to read the key during boot
            # postCreateHook = ''
            #   zfs set keylocation="prompt" "zroot/$name";
            # '';
          };
          "encrypt/services" = {
            type = "zfs_fs";
            options = {
              mountpoint = "none";
              compression = "zstd";
            };
          };
          #"encrypt/services/pgsql_16" = {
          #  type = "zfs_fs";
          #  options = {
          #    mountpoint = "legacy";
          #    compression = "zstd";
          #    recordsize = "16k";
          #  };
          #  mountpoint = "/var/lib/postgresql/16";
          #};
          # Dataset name kept as-is to avoid an on-disk `zfs rename`; only the
          # mountpoint moved from the old ollama path to llama-swap's state dir.
          "encrypt/services/ollama" = {
            type = "zfs_fs";
            options = {
              mountpoint = "legacy";
              compression = "zstd";
            };
            mountpoint = "/var/lib/private/llama-swap";
          };
          "encrypt/services/plex" = {
            type = "zfs_fs";
            options = {
              mountpoint = "legacy";
              compression = "zstd";
            };
            mountpoint = "/var/lib/plex";
          };
          # Attic chunks are 16-256 KiB; a 256K recordsize keeps each one in a
          # single block.
          "encrypt/services/attic" = {
            type = "zfs_fs";
            options = {
              mountpoint = "legacy";
              compression = "zstd";
              recordsize = "256K";
            };
            mountpoint = "/var/lib/attic-storage";
          };
          # Unfinished torrents arrive as scattered 16 KiB writes. The quota protects the other services on this pool.
          "encrypt/services/torrents-incomplete" = {
            type = "zfs_fs";
            options = {
              mountpoint = "legacy";
              compression = "lz4";
              recordsize = "16K";
              atime = "off";
              quota = "1T";
            };
            mountpoint = "/data/fastmirror/torrents-incomplete";
          };
        };
      };
    };
  };
}
