{ config, ... }:
{
  # Only reachable from lan-trusted, see ./firewall/rules
  luffy.caddy.enable = true;
  services.caddy.virtualHosts."${config.networking.fqdn}" = {
    luffy.strictTransportSecurity = true;
    extraConfig = ''
      handle /transmission* {
        reverse_proxy 127.0.0.1:9099 {
          header_up Host transmission44785124.luffy.cx
        }
      }
      handle {
        respond 404
      }
    '';
  };
}
