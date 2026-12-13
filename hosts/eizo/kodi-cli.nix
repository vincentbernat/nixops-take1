# kodi-cli talking to the Kodi instance on the TV LAN
pkgs:
let
  config = pkgs.writeTextDir ".kodirc" ''
    kodi.home.arpa
    8080
  '';
in
pkgs.writeShellScriptBin "kodi-cli" ''
  HOME=${config} exec ${pkgs.kodi-cli}/bin/kodi-cli "$@"
''
