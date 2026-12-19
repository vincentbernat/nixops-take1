{ config, lib, pkgs, ... }:
let
  interfaces = import ./interfaces.nix;
  lans = lib.filterAttrs (name: _: lib.hasPrefix "lan-" name) interfaces;
  hostName = "${config.networking.hostName}.home.arpa";
  unboundPort = 5352;

  # Network information from an IPv4 address with its prefix length.
  ipv4 = cidr:
    let
      parts = lib.splitString "/" cidr;
      prefix = lib.toInt (builtins.elemAt parts 1);
      address = lib.foldl (acc: o: acc * 256 + lib.toInt o) 0
        (lib.splitString "." (builtins.head parts));
      size = lib.foldl (acc: _: acc * 2) 1 (lib.range 1 (32 - prefix));
      network = address - lib.mod address size;
      toString = n: lib.concatMapStringsSep "."
        (i: builtins.toString (lib.mod (n / (lib.foldl (acc: _: acc * 256) 1 (lib.range 1 (3 - i)))) 256))
        [ 0 1 2 3 ];
    in
    {
      address = builtins.head parts;
      network = "${toString network}/${builtins.toString prefix}";
      first = toString (network + 1);
      second = toString (network + 2);
      beforeLast = toString (network + size - 2);
    };

  ether-wake = pkgs.linkFarm "ether-wake" [
    {
      name = "bin/ether-wake";
      path = "${pkgs.busybox}/bin/busybox";
    }
  ];
in
{
  networking = {
    useDHCP = false;
    useNetworkd = true;
    usePredictableInterfaceNames = false;
    nameservers = [ "127.0.0.1" ];
    search = [ "home.arpa" ];
  };
  services.resolved.enable = lib.mkForce false;

  environment.systemPackages = [
    ether-wake
    pkgs.iptables
  ];

  systemd.network = {
    enable = true;
    links."10-eth0" = {
      matchConfig.OriginalName = "eth0";
      linkConfig = {
        TCPSegmentationOffload = false;
        TCP6SegmentationOffload = false;
      };
    };
    netdevs = lib.mapAttrs'
      (name: iface: lib.nameValuePair "20-${name}" {
        netdevConfig = {
          Name = name;
          Kind = "vlan";
        };
        vlanConfig.Id = iface.vlan;
      })
      interfaces;
    networks = {
      "10-eth0" = {
        matchConfig.Name = "eth0";
        vlan = lib.attrNames interfaces;
        networkConfig = {
          DHCP = "no";
          LinkLocalAddressing = "no";
          KeepConfiguration = "yes";
        };
        linkConfig.RequiredForOnline = "carrier";
      };
    } // lib.mapAttrs'
      (name: iface: lib.nameValuePair "20-${name}" {
        matchConfig.Name = name;
        address = [ iface.ipv4 ] ++ lib.optional (iface ? ipv6) iface.ipv6;
        routes = lib.optional (iface ? gateway4) { Gateway = iface.gateway4; }
          ++ lib.optional (iface ? gateway6) { Gateway = iface.gateway6; };
        # Brought up by internet.service, after the firewall
        linkConfig = lib.mkIf (name == "internet") {
          RequiredForOnline = "routable";
          ActivationPolicy = "manual";
        };
      })
      interfaces;
  };

  # dnsmasq is the DNS server for local hosts. Unbound handles the
  # resolution of other names.
  services.unbound = {
    enable = true;
    resolveLocalQueries = false;
    settings.server.interface = [ "::1@${toString unboundPort}" ];
  };
  services.dnsmasq = {
    enable = true;
    resolveLocalQueries = false;
    settings = {
      port = 53;
      domain-needed = true;
      except-interface = "internet";
      domain = "home.arpa";
      no-hosts = true;
      no-resolv = true;
      server = [
        "::1#${toString unboundPort}"
        # Don't let Firefox switch to DoH
        "/use-application-dns.net/"
      ];
      cache-size = 0;

      dhcp-authoritative = true;
      dhcp-range = lib.concatLists (lib.mapAttrsToList
        (name: iface: [
          "set:${name},${(ipv4 iface.ipv4).second},${(ipv4 iface.ipv4).beforeLast},24h"
          "::,constructor:${name},ra-names"
        ])
        lans);
      synth-domain = lib.mapAttrsToList (name: iface: "home.arpa,${iface.ipv4},${name}-*") lans;
      host-record = lib.mapAttrsToList (_: iface: "${hostName},${(ipv4 iface.ipv4).first}") lans;
      dhcp-host = lib.mapAttrsToList (name: mac: "${mac},${name}") {
        gs110tp = "e4:f4:c6:f1:4c:7a";
        gs108t = "20:4e:7f:77:87:3f";
        hl-4150cdn = "00:1b:a9:9b:ea:82";
      };
      cname = "ntp.home.arpa,${hostName}";
      dhcp-option = [
        "option:ntp-server,0.0.0.0"
        "option6:ntp-server,[fe80::]"
        # Workaround for an odd bug with link-local addresses
        "option6:dns-server,[::]"
      ]
      # Route to other LANs through eizo
      ++ lib.mapAttrsToList
        (name: iface:
          let
            gateway = (ipv4 iface.ipv4).address;
            others = lib.attrValues (lib.removeAttrs lans [ name ]);
          in
          "tag:${name},option:classless-static-route,0.0.0.0/0,${gateway}"
            + lib.concatMapStrings (o: ",${(ipv4 o.ipv4).network},${gateway}") others)
        lans;
    };
  };

  services.chrony = {
    enable = true;
    extraConfig = ''
      allow all
    '';
  };

  services.avahi = {
    enable = true;
    settings = {
      server = {
        allow-interfaces = [ "lan-isolated" "lan-trusted" ];
        ratelimit-interval-usec = 1000000;
        ratelimit-burst = 1000;
      };
      publish = {
        disable-publishing = false;
        publish-addresses = true;
        publish-hinfo = false;
        publish-workstation = false;
      };
      reflector.enable-reflector = true;
    };
  };
}
