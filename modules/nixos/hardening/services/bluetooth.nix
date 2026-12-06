# bluetoothd parses data from radios in range (pairing, GATT, SDP, AVRCP), so
# it is a remote-input service. nixpkgs' module already sets most of the
# sandbox (ProtectSystem, ProtectProc, RestrictNamespaces, MemoryDenyWriteExecute,
# SystemCallFilter, ...) at normal priority and wins over these defaults; this
# adds what it lacks.
{commonHardening}: {
  config,
  lib,
  ...
}: {
  config = lib.mkIf config.hardware.bluetooth.enable {
    systemd.services.bluetooth.serviceConfig = lib.mapAttrs (_: lib.mkDefault) (commonHardening
      // {
        # Needs /dev/rfkill, /dev/uhid and /dev/uinput for input devices.
        PrivateDevices = false;
        # AF_BLUETOOTH is the HCI/management and L2CAP/RFCOMM sockets, netlink
        # is rfkill/uevents, AF_ALG is the kernel crypto API used for pairing.
        # AF_INET is only an ioctl handle for bridging PAN (tethering) links.
        RestrictAddressFamilies = ["AF_UNIX" "AF_NETLINK" "AF_BLUETOOTH" "AF_ALG" "AF_INET"];
        IPAddressDeny = "any";
      });
  };
}
