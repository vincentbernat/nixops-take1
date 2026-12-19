# kodi-send talking to the Kodi instance on the TV LAN
pkgs:
pkgs.writeShellScriptBin "kodi-send" ''
  exec ${pkgs.kodi}/bin/kodi-send --host=kodi.home.arpa "$@"
''
