{ inputs, pkgs, lib, ... }:
let
  sshKeys = [
    "ecdsa-sha2-nistp384 AAAAE2VjZHNhLXNoYTItbmlzdHAzODQAAAAIbmlzdHAzODQAAABhBC4e282KgIoAN3ZJpgjqBaOJphIkioUY6cXAH+MNv6v8dozu+gdxQU4M61kuf4M/LtzJrBzz3L67S1k6/g3MeaXmdYizLOieucryCbnpyikKrJ+jRktYTcxLw2viKo/M7Q== bernat@neo"
  ];
in
{
  # Nix
  nix = {
    # Only use Flakes
    package = pkgs.nix;
    extraOptions = ''
      experimental-features = nix-command flakes
    '';
    registry.nixpkgs.flake = inputs.nixpkgs;
    channel.enable = false;
    # Garbage collection
    gc = {
      automatic = true;
      dates = "03:15";
      options = "--delete-older-than 8d";
    };
  };
  # No need to change this when upgrading. See https://nixos.wiki/wiki/FAQ/When_do_I_update_stateVersion
  system.stateVersion = "23.11";

  # Firewall
  networking.firewall = {
    enable = true;
    rejectPackets = true;
    allowPing = true;
    allowedTCPPorts = [ 22 ];
  };
  networking.nat.externalInterface = "eth0";

  # Get kernel security fixes faster
  boot.kernelPackages =
    let
      system = pkgs.stdenv.hostPlatform.system;
      small = inputs.nixpkgs-small.legacyPackages.${system};
    in
    small.linuxPackages;

  # Better performance
  boot.kernelModules = [ "tcp_bbr" ];
  boot.kernel.sysctl = {
    "net.ipv4.tcp_min_snd_mss" = 536;
    "net.ipv4.tcp_congestion_control" = "bbr";
    # Workaround for ssh-keysign-pwn
    "kernel.yama.ptrace_scope" = 2;
  };

  # zram
  zramSwap = {
    enable = true;
    priority = 5;
    memoryPercent = 50;
  };

  # Lock modules
  security.lockKernelModules = true;

  # Services
  services.resolved.enable = true;
  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "prohibit-password";
      AcceptEnv = [ "LANG" "LC_*" ];
    };
  };
  services.fstrim = {
    enable = true;
  };
  services.logrotate.enable = true;

  # Packages
  environment.systemPackages = with pkgs;
    [
      bat
      dix
      ethtool
      fzf
      htop
      jq
      liboping
      mg
      mtr
      ncdu
      numactl
      sysstat
      tcpdump
      tmux
    ] ++ lib.optionals pkgs.stdenv.hostPlatform.isx86 [
      cpuid
      msr-tools
    ];
  programs.zsh.enable = true;

  # No X11. In the past, this could be done with `environment.noXlibs = true;',
  # but that would require recompiling too many stuff.
  programs.ssh.setXAuthLocation = false;
  security.pam.services.su.forwardXAuth = lib.mkForce false;
  fonts.fontconfig.enable = false;

  # Users
  users = {
    mutableUsers = false;
    users.root.openssh.authorizedKeys.keys = sshKeys;
    users.bernat = {
      isNormalUser = true;
      home = "/home/bernat";
      description = "Vincent Bernat";
      extraGroups = [ "wheel" ];
      shell = pkgs.zsh;
      openssh.authorizedKeys.keys = sshKeys;
    };
  };
  security.sudo.wheelNeedsPassword = false;

  documentation.enable = false;
}
