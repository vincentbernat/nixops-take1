{ pkgs, lib, ... }:
let
  ids = import ./ids.nix;
  kodi-cli = import ./kodi-cli.nix pkgs;
  dataDir = "/srv/system/mysql";
  dumpDir = "/srv/media/data";
in
{
  environment.systemPackages = [ kodi-cli ];

  # Shared library for Kodi clients
  luffy.containers.mysql = {
    mounts = [ dataDir dumpDir ];
    config = { pkgs, ... }: {
      users.users.mysql.uid = lib.mkForce ids.uids.mysql;
      users.groups.mysql.gid = lib.mkForce ids.gids.mysql;
      services.mysql = {
        enable = true;
        package = pkgs.mariadb_118;
        inherit dataDir;
        settings.mysqld.bind-address = "0.0.0.0";
      };
      systemd.services.mysql-dump = {
        description = "Dump all MySQL databases";
        startAt = "Mon 01:10";
        requires = [ "mysql.service" ];
        after = [ "mysql.service" ];
        path = [ pkgs.gzip pkgs.mariadb_118 ];
        serviceConfig.Type = "oneshot";
        script = ''
          mysqldump --all-databases | gzip -c > ${dumpDir}/mysqldump-$(date -I).gz
        '';
      };
    };
  };

  systemd.services.kodi-update-library = {
    description = "Update Kodi video library";
    startAt = "0/6:05";
    serviceConfig = {
      Type = "oneshot";
      User = "xbmc";
      ExecStart = "${kodi-cli}/bin/kodi-cli -m";
    };
  };
  systemd.services.kodi-clean-library = {
    description = "Clean Kodi video library";
    startAt = "03:45";
    serviceConfig = {
      Type = "oneshot";
      User = "xbmc";
      ExecStart = "${kodi-cli}/bin/kodi-cli -n";
    };
  };
}
