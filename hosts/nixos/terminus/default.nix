# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).
{
  config,
  pkgs,
  lib,
  inputs,
  outputs,
  ...
}:
{
  imports = [
    ../common # nixos common
    ../common/roles/server.nix
    ../../common # nixos AND nix-darwin common

    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./disko.nix
    ./disko-hdd-storage.nix # separate from other disko config to allow for adding drive w/o formatting existing drives
    ./networking.nix
    ./storage.nix

    # Core services kept online
    ../common/mixins/tailscale.nix
    ./services/acme.nix
    ./services/caddy.nix
    ./services/homepage

    # Optional application services.
    ./services/restic/backrest.nix
    ./services/copyparty.nix
    ./services/home-assistant
    ./services/ollama.nix
    ./services/brscan-skey.nix
    ./services/paperless.nix
    ./services/servarr
    ./services/samba.nix
    ./services/restic-server.nix
    ./services/healthchecks.nix
    ./services/restic
    # ./services/unifi.nix # disabled since 12/3/2025 (Dream Router 7 now runs Unifi)
    ./services/vscode-server.nix

    ../../../modules/nixos/backrest.nix
    ../../../modules/nixos/brscan-skey.nix
    ../../../modules/nixos/healthchecks.nix
    ../../../modules/nixos/rclone-sync.nix
    inputs.lanzaboote.nixosModules.lanzaboote
    inputs.copyparty.nixosModules.default
  ];

  nixpkgs.overlays = [
    outputs.overlays.stableNixd
    (_final: prev: {
      # TODO: Remove once the pinned nixpkgs matches the isd-tui wheel metadata.
      isd = prev.isd.overrideAttrs { pname = "isd-tui"; };
    })
  ];

  # Codex Remote exits its worktree setup login shell with nounset enabled.
  # Initialize the optional guards before NixOS's logout script reads them.
  environment.etc.bash_logout.text = lib.mkBefore ''
    : "''${__ETC_BASHLOGOUT_SOURCED=}" "''${NOSYSBASHLOGOUT=}"
  '';

  # specialisations (note the spelling!)
  specialisation = {
    graphical.configuration = {
      imports = [ ../common/mixins/gnome.nix ];

      environment.sessionVariables.SSH_AUTH_SOCK = "$HOME/.1password/agent.sock";

      services.gnome.gnome-remote-desktop.enable = true;
      systemd.services.gnome-remote-desktop.wantedBy = [ "graphical.target" ];

      home-manager.users.${config.hostSpec.username} = {
        dconf.settings = {
          "org/gnome/desktop/input-sources".xkb-options = [
            "ctrl:swap_lwin_lctl"
            "ctrl:swap_rwin_rctl"
          ];
          "org/gnome/shell".enabled-extensions = map (extension: extension.extensionUuid) [
            pkgs.gnomeExtensions.appindicator
            pkgs.gnomeExtensions.gsconnect
          ];
        };

        xdg.configFile."autostart/tailscale-systray.desktop".text = ''
          [Desktop Entry]
          Type=Application
          Name=Tailscale
          Comment=Tailscale system tray
          Exec=${lib.getExe pkgs.tailscale} systray
          TryExec=${lib.getExe pkgs.tailscale}
          Icon=network-vpn-symbolic
          Terminal=false
          X-GNOME-Autostart-enabled=true
        '';
        xdg.configFile."autostart/1password.desktop".text = ''
          [Desktop Entry]
          Type=Application
          Name=1Password
          Comment=Start 1Password in the background
          Exec=${lib.getExe config.programs._1password-gui.package} --silent
          Icon=1password
          Terminal=false
          StartupNotify=false
          X-GNOME-Autostart-enabled=true
        '';
      };

      programs._1password-gui = {
        enable = true;
        polkitPolicyOwners = [ config.hostSpec.username ];
      };
    };
  };

  systemd = {
    tmpfiles.rules = [
      "d /storage - - - - -"

      # Codex Remote's OS probe can run with a PATH that omits NixOS's system bin directory.
      "L /usr/bin/uname - - - - /run/current-system/sw/bin/uname"
    ];

    # Given that our systems are headless, emergency mode is useless.
    # We prefer the system to attempt to continue booting so
    # that we can hopefully still access it remotely.
    enableEmergencyMode = false;

    # For more detail, see:
    #   https://0pointer.de/blog/projects/watchdog.html
    settings.Manager = {
      KExecWatchdogSec = "1m";
      RebootWatchdogSec = "30s";
      RuntimeWatchdogSec = "15s";
    };

    sleep.settings.Sleep = {
      AllowHibernation = "no";
      AllowHybridSleep = "no";
      AllowSuspend = "no";
      AllowSuspendThenHibernate = "no";
    };
  };

  boot = {
    plymouth.enable = false;
    binfmt.emulatedSystems = [ "aarch64-linux" ];

    loader = {
      efi.canTouchEfiVariables = false;
      systemd-boot.enable = lib.mkForce false;
    };
    lanzaboote = {
      enable = true;
      pkiBundle = "/var/lib/sbctl";
    };
  };

  environment.systemPackages = [ pkgs.sbctl ];

  programs.mosh = {
    enable = true;
    openFirewall = true;
  };

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
  };

  hardware.printers = {
    ensureDefaultPrinter = "Brother_DCP_L2647DW";
    ensurePrinters = [
      {
        name = "Brother_DCP_L2647DW";
        description = "Brother DCP-L2647DW";
        deviceUri = "ipp://BRW44F79FE0D797.local/ipp/print";
        model = "everywhere";
      }
    ];
  };

  system.stateVersion = "25.11";
  home-manager.users.${config.hostSpec.username} = {
    home.stateVersion = "26.05";
    services.rex.extraListen = [ "tailnet://:7297" ];
  };
  users.users.${config.hostSpec.username}.extraGroups = [
    "media"
    "render"
  ];

  # List services that you want to enable:
  services = {
    fwupd.enable = true;
    hardware.bolt.enable = true;
    printing = {
      enable = true;
      browsed.enable = false;
    };
    smartd.enable = true;
    btrfs.autoScrub = {
      enable = true;
      interval = "monthly";
      fileSystems = [
        "/"
        "/storage"
      ];
    };
    networkd-dispatcher = {
      enable = true;
      rules."50-tailscale" = {
        onState = [ "routable" ];
        script = ''
          ${lib.getExe pkgs.ethtool} -K eth0 rx-udp-gro-forwarding on rx-gro-list off
        '';
      };
    };
    tailscale = {
      extraSetFlags = [ "--advertise-exit-node" ];
    };
  };
}
