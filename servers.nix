# All servers: the ones from CDKTF and the others. Additional NixOS modules
# can be put in modules.
(builtins.fromJSON (builtins.readFile ./cdktf.json)).servers.value ++ [
  {
    name = "eizo.luffy.cx";
    hardware = "eizo";
    ipv4Address = "82.65.183.113";
    ipv6Address = "2a01:e0a:f61:4db0::ffff";
    tags = [ ];
    modules = [ ./hosts/eizo ];
  }
]
