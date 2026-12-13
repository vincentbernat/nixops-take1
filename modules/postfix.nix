{ config, lib, ... }:
let
  cfg = config.luffy.postfix;
  transportFile = "postfix-transport";
  passwordFile = "postfix-sasl-passwd";
  keyCommand = line: [
    "bash"
    "-c"
    ''
      source <(pass show personal/nixops/secrets | grep '^POSTFIX_RELAY_')
      printf '%s\n' "${line}"
    ''
  ];
in
{
  options.luffy.postfix.enable = lib.mkEnableOption ''
    Postfix, sending all mail through the smart host from the
    POSTFIX_RELAY_HOST and POSTFIX_RELAY_AUTH secrets
  '';

  config = lib.mkIf cfg.enable {
    services.postfix = {
      enable = true;
      settings.main = {
        myhostname = config.networking.fqdn;
        myorigin = config.networking.domain;
        mydestination = [ ];
        mynetworks = [ "127.0.0.0/8" "[::1]/128" ];
        inet_interfaces = "loopback-only";
        maximal_queue_lifetime = "30d";

        transport_maps = [ "texthash:/var/keys/${transportFile}" ];
        smtp_tls_wrappermode = true;
        smtp_tls_security_level = "secure";
        smtp_sasl_auth_enable = true;
        smtp_sasl_security_options = "noanonymous";
        smtp_sasl_password_maps = "texthash:/var/keys/${passwordFile}";
      };
    };

    deployment.keys = {
      # Postfix reads these files while still root.
      ${transportFile} = {
        keyCommand = keyCommand "* smtp:[$POSTFIX_RELAY_HOST]:465";
        permissions = "0600";
        destDir = "/var/keys";
      };
      ${passwordFile} = {
        keyCommand = keyCommand "[$POSTFIX_RELAY_HOST]:465 $POSTFIX_RELAY_AUTH";
        permissions = "0600";
        destDir = "/var/keys";
      };
    };
    systemd.services.postfix =
      let
        units = [ "${transportFile}-key.service" "${passwordFile}-key.service" ];
      in
      {
        wants = units;
        after = units;
      };
  };
}
