{ pkgs, lib, ... }:
let
  ids = import ./ids.nix;
in
{
  imports = [
    ./firewall.nix
    ./flexget.nix
    ./kodi.nix
    ./network.nix
    ./nfs.nix
    ./transmission.nix
    ./web.nix
  ];

  # The firewall is in ./firewall. It needs many netfilter modules and they
  # are loaded when rules change.
  networking.firewall.enable = lib.mkForce false;
  security.lockKernelModules = lib.mkForce false;

  services.logind.settings.Login = lib.genAttrs [
    "HandlePowerKey"
    "HandleSuspendKey"
    "HandleHibernateKey"
    "HandleLidSwitch"
    "HandleLidSwitchExternalPower"
    "HandleLidSwitchDocked"
    "HandleRebootKey"
  ]
    (_: "ignore");

  luffy.postfix.enable = true;
  services.fwupd.enable = true;
  services.lldpd.enable = true;

  environment.systemPackages = with pkgs; [
    iptables
    lshw
    mmv
    parted
    pciutils
    smartmontools
    usbutils
  ];

  # Root password for the console
  deployment.keys.root-password = {
    keyCommand = [
      "bash"
      "-c"
      "pass show personal/nixops/secrets | sed -n 's/^EIZO_ROOT_PASSWORD_HASH=//p'"
    ];
    destDir = "/var/keys";
  };
  users.users.root.hashedPasswordFile = "/var/keys/root-password";

  # Users owning files on the NAS volumes. Some services run in containers but
  # the users should also exist on the host for the firewall.
  users.groups = {
    nas.gid = ids.gids.nas;
    xbmc.gid = ids.gids.xbmc;
    flexget.gid = ids.gids.flexget;
  };
  users.users = {
    bernat.extraGroups = [ "nas" ];
    xbmc = {
      isSystemUser = true;
      uid = ids.uids.xbmc;
      group = "xbmc";
      extraGroups = [ "nas" ];
    };
    transmission = {
      isSystemUser = true;
      uid = ids.uids.transmission;
      group = "nas";
    };
    flexget = {
      isSystemUser = true;
      uid = ids.uids.flexget;
      group = "flexget";
    };
  };
}
