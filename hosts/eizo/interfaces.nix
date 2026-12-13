# VLANs over eth0. Interfaces starting with "lan-" are LANs with DHCP.
{
  lan-isolated = {
    vlan = 1;
    ipv4 = "192.168.119.1/26";
  };
  lan-trusted = {
    vlan = 6;
    ipv4 = "192.168.117.1/26";
    ipv6 = "2a01:e0a:f61:4db0::ffff/64";
  };
  lan-guest = {
    vlan = 8;
    ipv4 = "192.168.118.1/26";
    ipv6 = "2a01:e0a:f61:4db1::ffff/64";
  };
  lan-games = {
    vlan = 9;
    ipv4 = "192.168.118.129/26";
    ipv6 = "2a01:e0a:f61:4db2::ffff/64";
  };
  lan-tv = {
    vlan = 10;
    ipv4 = "192.168.118.193/26";
    ipv6 = "2a01:e0a:f61:4db3::ffff/64";
  };
  internet = {
    vlan = 832;
    ipv4 = "82.65.183.113/24";
    ipv6 = "fe80::100/64";
    gateway4 = "82.65.183.254";
    gateway6 = "fe80::3a07:16ff:fe1d:9460";
  };
}
