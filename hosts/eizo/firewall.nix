{ pkgs, lib, ... }:
let
  interfaces = import ./interfaces.nix;
in
{
  boot.blacklistedKernelModules = [ "nf_nat_sip" "nf_conntrack_sip" ];

  # The rules also configure interfaces and enable forwarding.
  systemd.services.firewall = {
    description = "Setup firewall";
    unitConfig.DefaultDependencies = false;
    requires = [ "sys-subsystem-net-devices-eth0.device" ];
    after = [ "sys-subsystem-net-devices-eth0.device" ];
    before = [ "network-pre.target" ];
    wants = [ "network-pre.target" ];
    wantedBy = [ "multi-user.target" ];
    path = with pkgs; [ coreutils debianutils gnused iproute2 iptables procps util-linux zsh ];
    environment.__NIXOS_SET_ENVIRONMENT_DONE = "1"; # Otherwise, /etc/zshenv replaces PATH.
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # The rules need the interfaces before systemd-networkd creates them.
      ExecStartPre = lib.mapAttrsToList
        (name: iface: "-${pkgs.iproute2}/bin/ip link add link eth0 name ${name} type vlan id ${toString iface.vlan}")
        interfaces;
      ExecStart = "${./firewall}/run";
    };
  };

  systemd.services.systemd-networkd = {
    wants = [ "firewall.service" ];
    after = [ "firewall.service" ];
  };
  # "Manual" activation of internet to ensure the firewall is present.
  systemd.services.internet = {
    description = "Bring up Internet interface";
    requires = [ "firewall.service" "sys-subsystem-net-devices-internet.device" ];
    wants = [ "systemd-networkd.service" ];
    after = [ "firewall.service" "systemd-networkd.service" "sys-subsystem-net-devices-internet.device" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.systemd}/bin/networkctl up internet";
      ExecStop = "${pkgs.systemd}/bin/networkctl down internet";
    };
  };

  # Logging
  services.ulogd = {
    enable = true;
    settings =
      let
        stack = input: emu: "${input}:NFLOG,base1:BASE,ifi1:IFINDEX,ip2str1:IP2STR,print1:PRINTPKT,${emu}:LOGEMU";
        log = name: {
          file = "/var/log/ulog/${name}.log";
          sync = 1;
        };
      in
      {
        global = {
          logfile = "syslog";
          plugin = map (p: "${pkgs.ulogd}/lib/ulogd/ulogd_${p}.so") [
            "inppkt_NFLOG"
            "filter_IFINDEX"
            "filter_IP2STR"
            "filter_PRINTPKT"
            "output_LOGEMU"
            "raw2packet_BASE"
          ];
          stack = [
            (stack "inside" "emu1")
            (stack "outside" "emu2")
            (stack "inside-multicast" "emu3")
            (stack "outside-multicast" "emu4")
            (stack "rpfilter" "emu5")
          ];
        };
        inside.group = 1;
        outside.group = 2;
        inside-multicast.group = 101;
        outside-multicast.group = 102;
        rpfilter.group = 99;
        emu1 = log "rejected-inside";
        emu2 = log "rejected-outside";
        emu3 = log "rejected-inside-multicast";
        emu4 = log "rejected-outside-multicast";
        emu5 = log "rpfilter";
      };
  };
  systemd.tmpfiles.rules = [ "d /var/log/ulog 0750 root root -" ];
  services.logrotate.settings.ulogd = {
    files = "/var/log/ulog/*.log";
    frequency = "weekly";
    rotate = 4;
    compress = true;
    missingok = true;
    notifempty = true;
    postrotate = "systemctl reload ulogd.service";
  };
}
