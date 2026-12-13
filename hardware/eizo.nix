{ pkgs, modulesPath, ... }:
let
  dataVolume = name: {
    device = "/dev/nas/${name}";
    fsType = "ext4";
    options = [ "noatime" ];
  };
in
{
  imports = [
    "${modulesPath}/installer/scan/not-detected.nix"
  ];

  boot.initrd.availableKernelModules = [ "ahci" "xhci_pci" "ehci_pci" "sd_mod" ];
  boot.initrd.services.lvm.enable = true;
  hardware.cpu.intel.updateMicrocode = true;

  boot.loader = {
    grub = {
      enable = true;
      device = "nodev";
      efiSupport = true;
      configurationLimit = 10;
    };
    efi = {
      canTouchEfiVariables = true;
      efiSysMountPoint = "/boot/efi";
    };
  };

  boot.swraid = {
    enable = true;
    mdadmConf = ''
      ARRAY /dev/md/0 metadata=1.2 UUID=9ca39c9f:d1b2b861:cd952bac:a3bff2ef
      ARRAY /dev/md/1 metadata=1.2 UUID=59518fbc:295f215b:c1f0e9bf:b8de2308
      ARRAY /dev/md/2 metadata=1.2 UUID=6d9f2779:24a89ebf:35c53cd7:dc24b792
      PROGRAM ${pkgs.writeShellScript "mdadm-event" ''
        ${pkgs.util-linux}/bin/logger -p daemon.warning -t mdadm "$*"
      ''}
    '';
  };

  fileSystems = {
    "/" = {
      device = "/dev/eizo-vg/nixos";
      fsType = "ext4";
      options = [ "noatime" ];
    };
    "/boot/efi" = {
      device = "/dev/disk/by-uuid/2CEB-A473";
      fsType = "vfat";
      options = [ "umask=0077" ];
    };
    "/srv/flexget" = dataVolume "flexget";
    "/srv/system" = dataVolume "system";
    "/srv/media" = dataVolume "media";
  };
}
