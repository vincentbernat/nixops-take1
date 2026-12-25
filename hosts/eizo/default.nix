{ config, pkgs, lib, ... }:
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
    ./sftp.nix
    ./transmission.nix
    ./web.nix
  ];

  # The firewall is in ./firewall. It needs many netfilter modules and they
  # are loaded when rules change.
  networking.firewall.enable = lib.mkForce false;
  security.lockKernelModules = lib.mkForce false;

  luffy.postfix.enable = true;

  services = {
    logind.settings.Login = lib.genAttrs [
      "HandlePowerKey"
      "HandleSuspendKey"
      "HandleHibernateKey"
      "HandleLidSwitch"
      "HandleLidSwitchExternalPower"
      "HandleLidSwitchDocked"
      "HandleRebootKey"
    ]
      (_: "ignore");
    fwupd.enable = true;
    lldpd.enable = true;
    smartd = {
      enable = true;
      defaults.monitored = "-a -s (S/../.././02|L/../../6/04)"; # Short test: 2AM daily. Long test: 4AM on Saturday.
    };
  };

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
  users = {
    groups = {
      nas.gid = ids.gids.nas;
      flexget = { };
    };
    users = {
      bernat.extraGroups = [ "nas" ];
      kodi = {
        isSystemUser = true;
        uid = config.ids.uids.kodi;
        group = "nas";
      };
      transmission = {
        isSystemUser = true;
        uid = config.ids.uids.transmission;
        group = "nas";
      };
      flexget = {
        isSystemUser = true;
        uid = ids.uids.flexget;
        group = "flexget";
      };
    };
  };
}
