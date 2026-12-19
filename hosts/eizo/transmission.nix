{ lib, ... }:
let
  ids = import ./ids.nix;
  home = "/var/lib/transmission";
  download = "/srv/media/transmission";
in
{
  luffy.containers.transmission = {
    mounts = [ home download ];
    config = { pkgs, ... }: {
      users.groups.nas.gid = ids.gids.nas;
      users.users.transmission = {
        uid = lib.mkForce ids.uids.transmission;
        group = lib.mkForce "nas";
      };
      services.transmission = {
        enable = true;
        package = pkgs.transmission_4;
        inherit home;
        group = "nas";
        settings = {
          alt-speed-down = 200;
          alt-speed-up = 200;
          alt-speed-enabled = false;
          alt-speed-time-enabled = false;
          speed-limit-down = 30000;
          speed-limit-down-enabled = true;
          speed-limit-up = 6000;
          speed-limit-up-enabled = true;
          global-seedratio = 3.0;
          encryption = 2;
          peer-port = 9098;
          peer-limit-global = 240;
          peer-limit-per-torrent = 60;
          download-queue-enabled = true;
          download-queue-size = 5;
          umask = "002";
          rpc-enabled = true;
          rpc-bind-address = "127.0.0.1";
          rpc-port = 9099;
          rpc-url = "/transmission/";
          rpc-whitelist-enabled = true;
          rpc-whitelist = "127.0.0.1";
          rpc-host-whitelist = "transmission44785124.luffy.cx";
          download-dir = "${download}/complete/others";
          incomplete-dir = "${download}/incomplete";
          incomplete-dir-enabled = true;
          watch-dir-enabled = false;
        };
      };
      # Flexget puts files in other directories below the download directory.
      systemd.services.transmission.serviceConfig = {
        BindPaths = [ download ];
        # In a container, /run/host is read-only and systemd cannot set up a
        # root directory. See NixOS/nixpkgs#258793.
        RootDirectory = lib.mkForce "";
        RootDirectoryStartOnly = lib.mkForce false;
      };
    };
  };
}
