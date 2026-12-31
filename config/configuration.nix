# Edit this configuration file to define what should be installed on
# your system. Help is available in the configuration.nix(5) man page, on
# https://search.nixos.org/options and in the NixOS manual (`nixos-help`).
# You can use https://search.nixos.org/ to find more packages (and options).
# Rebuild command: sudo nixos-rebuild switch --upgrade

{ config, pkgs, lib, ... }:

let

  # Terminal & Users.
  terminal_id = "WS";
  main_user_name = "BRMusta";

  # Select your GPU: "amd" | "intel" | "nvidia" | "none"
  gpu = "nvidia";

  # Select your desktop: "cosmic" | "gnome" | "pantheon" | "none"
  desktop = "cosmic";

  # Main user apps.
  main_user_apps = with pkgs; [
    heroic
    prismlauncher
    qgis
  ];

  # Dev tools bundle.
  dev_tools = with pkgs; [
    git wget curl uv
    gcc gnumake cmake pkg-config binutils gdb autoconf automake libtool patch
    (python314.withPackages (ps: with ps; [
      # Python packages
    ]))
    cargo rustc rust-analyzer clippy rustfmt
  ];

  gpu_modules = {
    # AMD open-source driver (amdgpu + Mesa).
    amd = {
      services.xserver.videoDrivers = [ "amdgpu" ];
      boot.initrd.kernelModules = [ "amdgpu" ];   # early KMS
    };
    # Intel integrated graphics (Mesa + media acceleration).
    intel = {
      services.xserver.videoDrivers = [ "modesetting" ];
      hardware.graphics.extraPackages = with pkgs; [
          intel-media-driver   # VA-API for Broadwell and newer
          # intel-vaapi-driver # use this instead for older Intel GPUs
      ];
    };
    # Nvidia proprietary driver.
    nvidia = {
      services.xserver.videoDrivers = [ "nvidia" ];
      hardware.nvidia = {
        modesetting.enable = true;
        open = false;
        nvidiaSettings = true;
        # ".legacy_580" for gtx-1060 or ".stable" for latest stable
        package = config.boot.kernelPackages.nvidiaPackages.legacy_580;
      };
    };
    # Nothing extra (headless / default modesetting).
    none = { };
  };

  desktop_modules = {
    # --- COSMIC desktop ---
    cosmic = {
      # Enable the COSMIC (desktop environment + login manager).
      services.desktopManager.cosmic.enable = true;
      services.displayManager.cosmic-greeter.enable = true;
      # Optional: better desktop responsiveness (System76 scheduler).
      services.system76-scheduler.enable = true;
      # Optional: XWayland for X11 apps (enabled by default).
      services.desktopManager.cosmic.xwayland.enable = true;
      # Clipboard manager support in COSMIC (needed on some versions).
      environment.sessionVariables.COSMIC_DATA_CONTROL_ENABLED = "1";
      # Optional: remove COSMIC apps you don't want.
      # environment.cosmic.excludePackages = with pkgs; [
      #   cosmic-edit
      # ];
    };
    # --- GNOME desktop ---
    gnome = {
      # Enable the GNOME Desktop Environment.
      services.displayManager.gdm.enable = true;
      services.desktopManager.gnome.enable = true;
    };
    # --- Pantheon Desktop ---
    pantheon = {
      # Enable the X11 windowing system.
      services.xserver.enable = true;
      # Enable the Pantheon Desktop Environment.
      services.xserver.displayManager.lightdm.enable = true;
      services.desktopManager.pantheon.enable = true;
    };
    # --- No desktop --- (headless / server / custom WM)
    none = { };
  };

in

{

  imports =
    [ # Include the results of the hardware scan.
      ./hardware-configuration.nix
      gpu_modules.${gpu}
      desktop_modules.${desktop}
    ];


  # --- Boot ---
  # Use the systemd-boot EFI boot loader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Use latest kernel.
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # --- Locale / time ---
  # Automatic time zone (or: time.timeZone = "America/New_York").
  services.automatic-timezoned.enable = true;

  # Select internationalisation properties.
  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_US.UTF-8";
    LC_IDENTIFICATION = "en_US.UTF-8";
    LC_MEASUREMENT = "en_US.UTF-8";
    LC_MONETARY = "en_US.UTF-8";
    LC_NAME = "en_US.UTF-8";
    LC_NUMERIC = "en_US.UTF-8";
    LC_PAPER = "en_US.UTF-8";
    LC_TELEPHONE = "en_US.UTF-8";
    LC_TIME = "en_US.UTF-8";
  };

  # Configure keymap and console keymap
  services.xserver.xkb = {
    layout = "us";
    variant = "alt-intl";
  };
  console.keyMap = "dvorak";


  # --- Nix settings ---
  # Enable modern and experimental features
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  # Limits the number of entries in the Start menu
  boot.loader.systemd-boot.configurationLimit = 5;
  # GRUB : boot.loader.grub.configurationLimit = 5; # If use grub
  # Automatic garbage collector
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };
  # Before the GC, keep only the last 5 system generations.
  systemd.services.nix-gc.preStart = ''
    ${config.nix.package}/bin/nix-env \
      --profile /nix/var/nix/profiles/system \
      --delete-generations +5
  '';


  # --- Graphics ---
  hardware.graphics = {
    enable = true;   # on NixOS < 24.11 use hardware.opengl.enable
    enable32Bit = true;   # 32-bit apps/games (Steam, Wine)
  };


  # --- Audio ---
  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    # If you want to use JACK applications, uncomment this
    # jack.enable = true;
  };


  # --- Enable : Bluetooth / CUPS to print documents / touchpad support (enabled default in most desktopManager) ---
  hardware.bluetooth.enable = true;
  services.printing.enable = true;
  # services.libinput.enable = true;


  # --- Network settings ---
  # Define your hostname.
  networking.hostName = lib.toLower "${main_user_name}-${terminal_id}";
  # Enable networking
  networking.networkmanager.enable = true;
  networking.nameservers = [ "1.1.1.1" "8.8.8.8" ];
  # Enable the OpenSSH daemon.
  services.openssh.enable = true;
  # Enables wireless support via wpa_supplicant.
  # networking.wireless.enable = true;
  # Configure network proxy if necessary
  # networking.proxy.default = "http://user:password@proxy:port/";
  # networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";
  # Open ports in the firewall.
  # networking.firewall.allowedTCPPorts = [ ... ];
  # networking.firewall.allowedUDPPorts = [ ... ];
  # Or disable the firewall altogether.
  # networking.firewall.enable = false;


  # --- Terminal ---
  programs.zsh = {
    enable = true;
    autosuggestions.enable = true;
    syntaxHighlighting.enable = true;
    enableCompletion = true;
    histSize = 50000;
    histFile = "$HOME/.zsh_history";
    setOptions = [ "HIST_IGNORE_ALL_DUPS" ];
    shellAliases = {
      ll = "pwd && ls -lAh";
      edit = "sudo -e";
      update = "sudo nixos-rebuild switch --upgrade";
    };
  };
  users.defaultUserShell = pkgs.zsh;


  # --- Packages ---
  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;
  # Podman integration.
  virtualisation.podman.enable = true;
  virtualisation.podman.dockerCompat = true;
  # Flatpak services.
  services.flatpak.enable = false;
  # Install firefox.
  programs.firefox.enable = false;
  # List packages installed in system profile.
  environment.systemPackages = with pkgs; [
    gnome-boxes
    gnome-disk-utility
    google-chrome
    htop
    localsend
    onlyoffice-desktopeditors
    pdfarranger
    peazip
    simple-scan
    usbimager
    zed-editor
  ];


  # --- User ---
  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users."${lib.toLower main_user_name}" = {
    isNormalUser = true;
    description = main_user_name;
    extraGroups = [ "networkmanager" "wheel" ];
    packages = main_user_apps ++ dev_tools;
  };


  # --- Startup commands ---
  # Pull all local GitHub repositories.
  systemd.user.services.github_pull_all = {
    description = "Pull all local GitHub repositories";
    wantedBy = [ "default.target" ];
    path = [ pkgs.git pkgs.openssh ];
    environment.GIT_TERMINAL_PROMPT = "0";
    serviceConfig = {
      Type = "oneshot";
      Restart = "on-failure";
      RestartSec = "20s";
    };
    startLimitIntervalSec = 300;
    startLimitBurst = 5;
    script = ''
      log() { echo "[github_pull_all] $*"; }
      github_dir="$HOME/Documents/GitHub"
      [[ -d $github_dir ]] || { log "GitHub directory not found: $github_dir"; exit 0; }
      rc=0
      for d in "$github_dir"/*/; do
        [[ -e $d.git ]] || continue
        log "Updating $d"
        git -C "$d" pull --ff-only || { log "Failed to update $d"; rc=1; }
      done
      exit $rc
    '';
  };


  # --- Gaming ---
  programs.gamescope.enable = true;
  programs.gamemode.enable = true;
  # programs.steam.enable = true;


  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  # programs.mtr.enable = true;
  # programs.gnupg.agent = {
  #   enable = true;
  #   enableSSHSupport = true;
  # };

  # Copy the NixOS configuration file and link it from the resulting system
  # (/run/current-system/configuration.nix). This is useful in case you
  # accidentally delete configuration.nix.
  # system.copySystemConfiguration = true;

  # This option defines the first version of NixOS you have installed on this particular machine,
  # and is used to maintain compatibility with application data (e.g. databases) created on older NixOS versions.
  # Most users should NEVER change this value after the initial install, for any reason,
  # even if you've upgraded your system to a new NixOS release.
  # This value does NOT affect the Nixpkgs version your packages and OS are pulled from,
  # so changing it will NOT upgrade your system - see https://nixos.org/manual/nixos/stable/#sec-upgrading for how
  # to actually do that.
  # This value being lower than the current NixOS release does NOT mean your system is
  # out of date, out of support, or vulnerable.
  # Do NOT change this value unless you have manually inspected all the changes it would make to your configuration,
  # and migrated your data accordingly.
  # For more information, see `man configuration.nix` or https://nixos.org/manual/nixos/stable/options#opt-system.stateVersion .
  system.stateVersion = "26.11"; # Did you read the comment?

}
