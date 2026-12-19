{ ... }:
let
  ids = import ./ids.nix;
  home = "/srv/flexget";
  # The database is stored next to the configuration file.
  configFile = "${home}/.flexget/config.yml";
  moveFrom = "/srv/media/transmission/complete/TV";
  moveTo = "/srv/media/TV";
in
{
  luffy.containers.flexget = {
    mounts = [ home "/srv/media" ];
    config = { pkgs, ... }: {
      users.groups = {
        nas.gid = ids.gids.nas;
        xbmc.gid = ids.gids.xbmc;
        flexget.gid = ids.gids.flexget;
      };
      users.users = {
        flexget = {
          isSystemUser = true;
          uid = ids.uids.flexget;
          group = "flexget";
          inherit home;
        };
        xbmc = {
          isSystemUser = true;
          uid = ids.uids.xbmc;
          group = "xbmc";
          extraGroups = [ "nas" ];
        };
      };

      environment.systemPackages = [ pkgs.flexget ];

      systemd.services.flexget = {
        description = "Run FlexGet tasks";
        startAt = "*:33";
        serviceConfig = {
          Type = "oneshot";
          User = "flexget";
          ExecStartPre = "${pkgs.coreutils}/bin/ln -sfn ${./flexget.yml} ${configFile}";
          ExecStart = "${pkgs.flexget}/bin/flexget -c ${configFile} --cron execute";
        };
      };

      # Move finished episodes to their final place, when the directory for
      # the show exists.
      systemd.services.flexget-move = {
        description = "Move episodes downloaded by FlexGet";
        startAt = "*:0/10";
        path = [ (import ./kodi-cli.nix pkgs) ];
        serviceConfig = {
          Type = "oneshot";
          User = "xbmc";
          ExecStart = pkgs.writeScript "flexget-move" ''
            #!${pkgs.zsh}/bin/zsh
            setopt extendedglob
            from=${moveFrom}
            to=${moveTo}

            [[ -d $from ]] || exit 0
            new=0
            cd $from
            for f in **/*.{mkv,avi,mp4}(NLM+100) **/*.srt(N); do
                target=$to/''${f%%/*}
                [[ ! -d $target ]] || {
                    mv $f $target/.
                    new=1
                }
            done
            for f in **/{*.{txt,nfo,jpg,exe,png},[Ss]ample[.-]*{mkv,mp4},*[.-][Ss]ample.{mkv,mp4},RARBG{.com,}.mp4}(N); do
                rm $f
            done
            for d in **/*(N/^F); do
                rmdir $d
            done
            (( ! $new )) || kodi-cli -m > /dev/null
          '';
        };
      };
    };
  };
}
