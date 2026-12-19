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

Colmena uploads the root password only on deploy. For the console on the first
boot, copy it from the workstation:

```
pass show personal/nixops/secrets \
  | sed -n 's/^EIZO_ROOT_PASSWORD_HASH=//p' \
  | ssh root@eizo 'install -D -m 0600 /dev/stdin /mnt/var/keys/root-password'
```

## First boot

`grub-install` puts NixOS first in the boot order. Put Debian first again and
boot NixOS only once. If it does not work, a power cycle boots Debian.

```
efibootmgr                         # NixOS-boot-efi = 0001
efibootmgr -o 0000,0001,0003,0002
efibootmgr -n 0001
reboot
```

When NixOS works, make it the default:

```
efibootmgr -o 0004,0000,0003,0002
```

# Rollback to Debian

Boot the Debian entry (`efibootmgr -n 0000`, or from the firmware menu). Both
systems use the same user IDs, so the NAS volumes work with both.

# TODO: drop fixed user IDs

`hosts/eizo/ids.nix` keeps the user and group IDs from Debian, so both systems
can use the NAS volumes. Once Debian is gone, most of them can go away.

The plan is to keep only the GID of `nas`:

1. Put the shared media in the `nas` group, with setgid directories and a
   default ACL, so that any member of `nas` can write, whatever its UID:

   ```
   chgrp -R nas /srv/media
   find /srv/media -type d -exec chmod g+s {} +
   setfacl -R -m g:nas:rwX -m d:g:nas:rwX /srv/media
   ```

2. In the firewall, match services by cgroup instead of by user. For example,
   replace `-m owner --uid-owner flexget` with
   `-m cgroup --path system.slice/container@flexget.service/…`. Find the exact
   path of a service with `systemctl status` on the host. Each path should be
   checked, as they are long and depend on systemd-nspawn.

3. Use `DynamicUser` for the services in containers, with `nas` as a
   supplementary group when they need the media. For private data
   (`/srv/flexget`, `/srv/system/mysql`, `/var/lib/transmission`), chown the
   directory when the service starts and give it back to `nobody` when it stops,
   as for GoatCounter (see `modules/goatcounter.nix`).

4. For NFS, use `anonuid=65534` (`nobody`) with the GID of `nas`. Files written
   by Kodi are then writable by the members of `nas`.

5. Remove the users from the host and the IDs from `hosts/eizo/ids.nix`,
   except `nas`.
