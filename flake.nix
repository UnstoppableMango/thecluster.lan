{
  description = "THECLUSTER internal dashboard";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs?ref=nixos-unstable";
    systems.url = "github:UnstoppableMango/nix-systems";

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };

    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    bun2nix = {
      url = "github:nix-community/bun2nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    gomod2nix = {
      url = "github:nix-community/gomod2nix";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.inputs.systems.follows = "systems";
    };

    mynix = {
      url = "github:UnstoppableMango/nix";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
      inputs.gomod2nix.follows = "gomod2nix";
      inputs.systems.follows = "systems";
      inputs.treefmt-nix.follows = "treefmt-nix";
    };

    # Not following nixpkgs: tdl builds with a newer Go than this one pins.
    tdl = {
      url = "github:UnstoppableMango/tdl";
      inputs.systems.follows = "systems";
      inputs.flake-parts.follows = "flake-parts";
      inputs.treefmt-nix.follows = "treefmt-nix";
    };
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = import inputs.systems;

      imports = with inputs; [
        systems.flakeModule or { }
        treefmt-nix.flakeModule
        tdl.flakeModules.default
        mynix.flakeModules.ci
      ];

      perSystem =
        {
          config,
          inputs',
          lib,
          system,
          ...
        }:
        let
          pkgs = import inputs.nixpkgs {
            inherit system;
            overlays = with inputs; [
              bun2nix.overlays.default
              gomod2nix.overlays.default
            ];
          };

          version = "0.1.0";

          api = pkgs.callPackage ./nix/api.nix {
            inherit pkgs version;
          };
          web = pkgs.callPackage ./nix/web.nix {
            inherit pkgs version;
          };
          app = pkgs.callPackage ./nix/app.nix {
            inherit pkgs api web;
          };
          ctr = pkgs.callPackage ./nix/ctr.nix {
            inherit pkgs app;
          };
        in
        {
          _module.args = { inherit pkgs; };

          packages = {
            inherit
              api
              app
              ctr
              web
              ;
            default = app;
          };

          apps.api = {
            type = "app";
            program = "${api}/bin/thecluster-api";
            meta.description = "THECLUSTER API";
          };

          # Runs from the repository root, where the go target's out() resolves.
          tdl = {
            enable = true;
            package = inputs'.tdl.packages.default;
            # Only what the checks read, so other changes reuse their results.
            src = lib.fileset.toSource {
              root = ./.;
              fileset = lib.fileset.unions [
                ./model
                ./api/internal/model
              ];
            };
            files = [ "model/cluster.tdl" ];
            gen.files = [ "model/cluster.tdl" ];
          };

          devShells.default = pkgs.mkShell {
            inputsFrom = [ config.devShells.tdl ];
            packages = with pkgs; [
              actionlint
              air
              bun
              bun2nix
              docker
              gh
              go
              gomod2nix
              gopls
              kind
              kubernetes-helm
              nil
              nixfmt
              nodejs
              podman
            ];

            AIR = "${pkgs.air}/bin/air";
            BUN = "${pkgs.bun}/bin/bun";
            BUN2NIX = "${pkgs.bun2nix}/bin/bun2nix";
            GO = "${pkgs.go}/bin/go";
            GOMOD2NIX = "${pkgs.gomod2nix}/bin/gomod2nix";
            HELM = "${pkgs.kubernetes-helm}/bin/helm";
            NIXFMT = "${pkgs.nixfmt}/bin/nixfmt";
            TDL = "${config.tdl.package}/bin/tdl";
          };

          ci.fixup = {
            runtimeInputs = with pkgs; [
              bun2nix
              gomod2nix
              nixfmt
            ];
            steps = [
              "gomod2nix generate --dir api"
              "bun2nix -l web/bun.lock -o web/bun.nix"
              "nixfmt web/bun.nix"
            ];
          };

          treefmt = {
            programs.gofmt.enable = true;
            programs.nixfmt.enable = true;
          };
        };
    };
}
