{ config, pkgs, lib, ... }:
let
  chroot = "/srv/sftp/tv";
in
{
  fileSystems."${chroot}/TV" = {
    device = "/srv/media/TV";
    fsType = "none";
    options = [ "bind" "ro" ];
  };
  # sshd wants the chroot and its parents owned by root and not writable by others
  systemd.tmpfiles.rules = [
    "d /srv/sftp 0755 root root -"
    "d ${chroot} 0755 root root -"
  ];

  users.users.tv = {
    isSystemUser = true;
    group = "nogroup";
    home = "/";
  };

  # sshd reads this file as the target user
  deployment.keys.sftp-tv-keys = {
    keyCommand = [ "pass" "show" "personal/nixops/eizo/sftp-tv" ];
    user = "tv";
    group = "nogroup";
    permissions = "0400";
    destDir = "/var/keys";
  };

  services.openssh.extraConfig = ''
    Match User tv
      AuthorizedKeysFile /var/keys/sftp-tv-keys
      ChrootDirectory ${chroot}
      ForceCommand internal-sftp -R -d /TV
      AllowTcpForwarding no
      AllowAgentForwarding no
      X11Forwarding no
      PermitTTY no
      PermitTunnel no
  '';
}
