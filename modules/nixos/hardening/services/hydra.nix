# hydra-server (the web UI/API) runs as an unprivileged user but holds DB
# credentials and talks to the nix daemon; it is the one Hydra unit that
# parses requests from the network. Same shape as the sandbox nixpkgs already
# gives hydra-queue-runner. Left alone on purpose: hydra-evaluator (git/ssh
# fetchers, nix-eval-jobs) and hydra-notify, which spawns the system sendmail
# (postfix needs AF_NETLINK and its maildrop spool, setuid wrappers need
# NoNewPrivileges off) and compresses logs under build-logs, so a sandbox
# that fits one MTA breaks another.
{commonHardening}: {
  config,
  lib,
  ...
}: {
  config = lib.mkIf config.services.hydra.enable {
    systemd.services.hydra-server.serviceConfig = lib.mapAttrs (_: lib.mkDefault) (commonHardening
      // {
        # DB and nix daemon sockets; the listener.
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
        PrivateUsers = true;
        ProtectProc = "invisible";
        ProcSubset = "pid";
        SystemCallFilter = commonHardening.SystemCallFilter ++ ["~@privileged" "~@resources"];
        UMask = "0022";
        # NixOS/hydra#977 runs every Hydra unit with this off.
        MemoryDenyWriteExecute = false;
        # Perl's XDG cache (HYDRA_DATA/www/.cache), build logs, GC roots and the nix daemon socket.
        ReadWritePaths = ["/var/lib/hydra/www" "/var/lib/hydra/build-logs" "/nix/var/nix/gcroots/hydra" "/nix/var/nix/daemon-socket/socket"];
        ReadOnlyPaths = ["/nix/"];
      });
  };
}
