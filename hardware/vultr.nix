{ modulesPath, ... }:
{
  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
  };
  swapDevices = [
    {
      device = "/dev/disk/by-label/swap";
      priority = 1;
    }
  ];
  boot = {
    loader.grub.device = "/dev/vda";
  };
  imports = [
    "${modulesPath}/profiles/qemu-guest.nix"
  ];
}
