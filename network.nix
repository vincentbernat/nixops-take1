{ inputs }:
let
  lib = inputs.nixpkgs.lib;
  shortName = name: builtins.elemAt (lib.splitString "." name) 0;
  domainName = name: lib.concatStringsSep "." (builtins.tail (lib.splitString "." name));
  taggedValue = tags: prefix:
    let
      values = map (lib.removePrefix "${prefix}:") (builtins.filter (lib.hasPrefix "${prefix}:") tags);
    in
    if values == [ ] then null else builtins.head values;
  server = { name, ipv4Address, ipv6Address, storage, tags, modules }: {
    deployment.targetHost = name;
    imports = [
      {
        _module.args = {
          inherit inputs;
        };
        luffy.host = {
          inherit ipv4Address ipv6Address storage;
          gateway4 = taggedValue tags "gateway4";
          gateway6 = taggedValue tags "gateway6";
          tags = builtins.filter (t: !lib.hasPrefix "gateway4:" t && !lib.hasPrefix "gateway6:" t) tags;
        };
      }
      {
        networking = {
          hostName = shortName name;
          domain = domainName name;
        };
      }
      ./modules
      ./tags/common.nix
    ] ++ modules;
  };
  cdktf-servers-json = (lib.importJSON ./cdktf.json).servers.value;
  cdktf-servers = map
    (s:
      let
        tag-imports = builtins.filter (t: builtins.pathExists t) (map (t: ./tags + "/${t}.nix") s.tags);
      in
      {
        name = shortName s.name;
        value = server {
          inherit (s) name ipv4Address ipv6Address tags;
          storage = s.storage or null;
          modules = [
            (./hardware/. + "/${s.hardware}.nix")
          ] ++ tag-imports;
        };
      })
    cdktf-servers-json;
  # Servers not managed with CDKTF
  other-servers = [
    {
      name = "eizo";
      value = server {
        name = "eizo.luffy.cx";
        ipv4Address = "82.65.183.113";
        ipv6Address = "2a01:e0a:f61:4db0::ffff";
        storage = null;
        tags = [ ];
        modules = [ ./hardware/eizo.nix ./hosts/eizo ];
      };
    }
  ];
in
{
  meta = {
    description = "Luffy infrastructure";
    nixpkgs = import inputs.nixpkgs {
      system = "x86_64-linux";
      overlays = [ inputs.self.overlays.default ];
      config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) [ "microcode-intel" ];
    };
  };
} // builtins.listToAttrs (cdktf-servers ++ other-servers)
