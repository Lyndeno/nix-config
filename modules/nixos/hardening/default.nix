# meta.description = "systemd sandboxing for individual services, one file per unit"
#
# Each file in ./services hardens one unit, only when its service is enabled,
# by merging commonHardening with its own loosening. Values are mkDefault so
# nixpkgs' explicit settings win and a host can relax one with a plain
# definition. When a service is upstreamed, its merged set is inlined into the
# nixpkgs module, like automatic-timezoned's commonHardening. Every *.nix in
# ./services is imported, so hardening a new service is just a new file.
{lib, ...}: let
  # Strict baseline; services opt out of what they need.
  commonHardening = {
    CapabilityBoundingSet = "";
    LockPersonality = true;
    MemoryDenyWriteExecute = true;
    NoNewPrivileges = true;
    PrivateDevices = true;
    PrivateTmp = true;
    ProtectClock = true;
    ProtectControlGroups = true;
    ProtectHome = true;
    ProtectHostname = true;
    ProtectKernelLogs = true;
    ProtectKernelModules = true;
    ProtectKernelTunables = true;
    ProtectSystem = "strict";
    RemoveIPC = true;
    RestrictAddressFamilies = ["AF_UNIX"];
    RestrictNamespaces = true;
    RestrictRealtime = true;
    RestrictSUIDSGID = true;
    SystemCallArchitectures = "native";
    SystemCallErrorNumber = "EPERM";
    SystemCallFilter = ["@system-service"];
    UMask = "0077";
  };
  dir = ./services;
  files = lib.filterAttrs (n: t: t == "regular" && lib.hasSuffix ".nix" n) (builtins.readDir dir);
in {
  imports = map (n: import (dir + "/${n}") {inherit commonHardening;}) (builtins.attrNames files);
}
