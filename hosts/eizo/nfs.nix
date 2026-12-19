{ config, pkgs, lib, ... }:
let
  ids = import ./ids.nix;
  clients = [ "eizo.home.arpa" "kodi.home.arpa" ];
  exports = {
    movies = "/srv/media/Film";
    tv = "/srv/media/TV";
    music = "/srv/media/Music";
  };
in
{
  fileSystems = lib.mapAttrs'
    (name: path: lib.nameValuePair "/nfs/${name}" {
      device = path;
      fsType = "none";
      options = [ "bind" ];
    })
    exports;

  services.nfs.server = {
    enable = true;
    mountdPort = 17865;
    exports = lib.concatMapStrings
      (name: "/nfs/${name} "
        + lib.concatMapStringsSep " "
        (host: "${host}(rw,all_squash,no_subtree_check,insecure,anonuid=${toString config.ids.uids.kodi},anongid=${toString ids.gids.nas})")
        clients
        + "\n")
      (lib.attrNames exports);
  };

  # Clients are known by their names and their addresses may change.
  systemd.services.nfs-exportfs = {
    description = "Refresh NFS exports";
    after = [ "nfs-server.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.nfs-utils}/bin/exportfs -r";
    };
  };
  systemd.timers.nfs-exportfs = {
    wantedBy = [ "timers.target" ];
    timerConfig.OnCalendar = "*:0/10";
  };
}
