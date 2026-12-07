{
  description = "Nix configuration - Darwin and NixOS";

  inputs = {
    # package repos
    nixpkgs-stable.url = "https://channels.nixos.org/nixos-26.11/nixexprs.tar.zst";
    nixpkgs.url = "https://channels.nixos.org/nixpkgs-unstable/nixexprs.tar.zst";
    determinate.url = "https://flakehub.com/f/DeterminateSystems/determinate/3";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-darwin = {
      url = "github:nix-darwin/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-homebrew.url = "github:zhaofengli/nix-homebrew";

    # agenix
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    lanzaboote = {
      url = "github:nix-community/lanzaboote";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # deploy-rs
    deploy-rs = {
      url = "github:serokell/deploy-rs";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # zig nightly overlay
    zig = {
      url = "github:mitchellh/zig-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # disko
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    copyparty.url = "github:9001/copyparty";

    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/snapshot.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # using Nixpkgs version as the rebuilds/ compilation is lengthy
    # herdr = {
    #   url = "github:herdrdev/herdr/v0.9.0";
    #   inputs.nixpkgs.follows = "nixpkgs";
    # };

    isd = {
      url = "github:isd-project/isd";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixos-hardware.url = "github:nixos/nixos-hardware";

    # recyclarr-templates.url = "github:recyclarr/config-templates";
    # recyclarr-templates.flake = false;
  };

  outputs =
    {
      self,
      nixpkgs,
      treefmt-nix,
      ...
      # secrets
    }@inputs:
    let
      inherit (self) outputs;
      overlays = import ./overlays { inherit inputs; };
      nixosModules = import ./modules/nixos;
      darwinModules = import ./modules/darwin;
      helper = import ./lib { inherit inputs outputs; };

      commonHostSpec = {
        username = "joseph";
        uid = 1000;
        userFullName = "Joseph Stahl";
        passwordFile = ./secrets/users/joseph.age;
        tailnet = "taildbd4c.ts.net";
      };
      myConfig = {
        keys = import ./keys;
        nixAccessTokensFile = ./secrets/ghToken.age;
      };

      treefmtEval = helper.forAllSystems (
        system: treefmt-nix.lib.evalModule nixpkgs.legacyPackages.${system} ./treefmt.nix
      );

      pkgsFor = helper.forAllSystems (
        system:
        import nixpkgs {
          inherit system;
          config.allowUnfreePredicate =
            package:
            builtins.elem (nixpkgs.lib.getName package) [
              "brscan-skey"
              "chatgpt"
            ];
        }
      );

      packages =
        nixpkgs.lib.attrsets.recursiveUpdate
          (helper.forAllSystems (system: import ./pkgs { pkgs = pkgsFor.${system}; }))
          (
            helper.forLinuxSystems (
              system:
              let
                linuxPackages = import ./pkgsLinux { pkgs = pkgsFor.${system}; };
              in
              if system == "x86_64-linux" then
                linuxPackages
              else
                builtins.removeAttrs linuxPackages [ "brscan-skey" ]
            )
          );

      updatePackagesApp =
        system:
        let
          inherit (nixpkgs) lib;
          pkgs = nixpkgs.legacyPackages.${system};
          updateablePackages = lib.filterAttrs (_: package: package ? updateScript) packages.${system};
          updateCommands = lib.mapAttrsToList (
            attrPath: package:
            let
              updateScript = package.updateScript.command or package.updateScript;
            in
            ''
              echo "Updating ${attrPath}"
              export UPDATE_NIX_ATTR_PATH=${lib.escapeShellArg attrPath}
              export UPDATE_NIX_NAME=${lib.escapeShellArg package.name}
              export UPDATE_NIX_PNAME=${lib.escapeShellArg (package.pname or (lib.getName package))}
              export UPDATE_NIX_OLD_VERSION=${lib.escapeShellArg (package.version or (lib.getVersion package))}
              ${lib.escapeShellArgs (map toString (lib.toList updateScript))}
            ''
          ) updateablePackages;
          updater = pkgs.writeShellApplication {
            name = "update-packages";
            runtimeInputs = [ pkgs.git ];
            text = ''
              repo_root="$(git rev-parse --show-toplevel)"
              cd "$repo_root"

              ${lib.concatStringsSep "\n" updateCommands}
            '';
          };
        in
        {
          type = "app";
          program = lib.getExe updater;
        };
    in
    {
      inherit
        overlays
        packages
        nixosModules
        darwinModules
        ;

      formatter = helper.forAllSystems (system: treefmtEval.${system}.config.build.wrapper);
      apps = helper.forAllSystems (system: {
        update-packages = updatePackagesApp system;
      });
      checks = helper.forAllSystems (system: {
        formatting = treefmtEval.${system}.config.build.check self;
        brscan-skey = pkgsFor.${system}.callPackage ./pkgsLinux/brscan-skey/tests.nix { };
      });

      # NixOS configuration entrypoint
      nixosConfigurations = {
        terminus = helper.mkNixos {
          hostSpec = commonHostSpec // {
            hostName = "terminus";
            platform = "x86_64-linux";
            role = "server";
          };
          inherit myConfig;
        };
        orbstack = helper.mkNixos {
          hostSpec = commonHostSpec // {
            hostName = "orbstack";
            platform = "aarch64-linux";
            role = "containerGuest";
          };
          inherit myConfig;
        };
        iso-gnome = helper.mkNixos {
          hostSpec = commonHostSpec // {
            cliProfile = "minimal";
            hostName = "iso-gnome";
            # A freshly booted installer cannot possess any persistent host's
            # Agenix identity. Use the upstream live-user authentication.
            passwordFile = null;
            platform = "x86_64-linux";
            role = "installer";
            userFullName = "Joseph (Nix Installer)";
          };
          myConfig = myConfig // {
            nixAccessTokensFile = null;
          };
        };
      };

      darwinConfigurations = {
        Josephs-MacBook-Air = helper.mkDarwin {
          hostSpec = commonHostSpec // {
            hostName = "Josephs-MacBook-Air";
            platform = "aarch64-darwin";
            role = "workstation";
            uid = 501;
          };
          inherit myConfig;
        };
      };

      deploy.nodes = {
        terminus = {
          # override hostname with `nix run github:serokell/deploy-rs .#terminus -- --hostname 192.168.1.10`
          # (if DNS not yet set up/ working)
          hostname = "terminus.josephstahl.com";
          profiles.system = {
            path = inputs.deploy-rs.lib.x86_64-linux.activate.nixos self.nixosConfigurations.terminus;
            sshUser = "joseph";
            user = "root";
            magicRollback = true;
            remoteBuild = true; # since it may be cross-platform
          };
        };
      };

      # `nix develop`
      devShells = helper.forAllSystems (
        system:
        import ./shell.nix {
          pkgs = import nixpkgs {
            inherit system;
            overlays = [ overlays.default ];
          };
        }
      );
    };

  # configure nix
  nixConfig = {
    commit-lockfile-summary = "flake: bump inputs";
    extra-substituters = [
      "https://install.determinate.systems"
    ];
    extra-trusted-public-keys = [
      "cache.flakehub.com-3:hJuILl5sVK4iKm86JzgdXW12Y2Hwd5G07qKtHTOcDCM="
    ];
  };
}
