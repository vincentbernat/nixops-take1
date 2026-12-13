# eizo

*eizo* is a NAS, media server and router. It is declared in `servers.nix`.
Deploy it with:

    nix run .#deploy eizo

# Installing NixOS from Debian

NixOS is installed in a new logical volume, `eizo-vg/nixos`, with `/boot` inside
it. Debian keeps its root volume and its `/boot` partition and stays bootable
as a fallback. The EFI partition is shared.

`colmena apply` only works on a running NixOS. The first installation is done
with `nixos-install` from Debian.

## Before starting

- GRUB from NixOS is not signed, so Secure Boot needs to be disabled. Check with
  `mokutil --sb-state`.
- No account has a password. Maybe I need to set one with
  `users.users.root.hashedPassword`?

## Prepare the new root

On eizo, as root:

```
lvcreate -L 30G -n nixos eizo-vg
mkfs.ext4 /dev/eizo-vg/nixos
mount /dev/eizo-vg/nixos /mnt
mkdir -p /mnt/boot/efi /mnt/nix /nix
mount --bind /boot/efi /mnt/boot/efi
mount --bind /mnt/nix /nix
curl -sSfL https://install.determinate.systems/nix | sh -s -- install linux --init none --no-confirm
```

With the bind mount, the Nix store is directly on the new volume.

## Build and copy

From this repository:

```
nix run .#certificates
colmena build --on eizo
nix copy --no-check-sigs \
  --to 'ssh-ng://root@eizo.luffy.cx?remote-program=/nix/var/nix/profiles/default/bin/nix-daemon' \
  /nix/store/…-nixos-system-eizo-…
```

## Install

On eizo:

```
. /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
nix shell nixpkgs#nixos-install-tools
nixos-install --root /mnt --system /nix/store/…-nixos-system-eizo-… --no-root-passwd
```

GRUB is installed in `EFI/NixOS-boot` on the EFI partition, with a new boot
entry.

## First boot

`grub-install` puts NixOS first in the boot order. Put Debian first again and
boot NixOS only once. If it does not work, a power cycle boots Debian.

```
efibootmgr                         # find the NixOS-boot entry, for example 0004
efibootmgr -o 0000,0004,0003,0002
efibootmgr -n 0004
reboot
```

When NixOS works, make it the default:

```
efibootmgr -o 0004,0000,0003,0002
```

# Rollback to Debian

Boot the Debian entry (`efibootmgr -n 0000`, or from the firmware menu). Both
systems use the same user IDs, so the NAS volumes work with both.
