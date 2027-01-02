{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    treefmt-nix.url = "github:numtide/treefmt-nix";
    treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";
  };
  outputs =
    {
      self,
      nixpkgs,
      treefmt-nix,
    }:
    let
      each =
        f:
        nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ] (
          system:
          let
            pkgs = nixpkgs.legacyPackages.${system};
            fmt = treefmt-nix.lib.evalModule pkgs ./treefmt.nix;
          in
          f pkgs fmt
        );
    in
    {
      devShells = each (
        pkgs: fmt: {
          default = pkgs.mkShell {
            inputsFrom = [ fmt.config.build.devShell ];
            packages = with pkgs; [
              git
              nodejs_26
              cargo
              rustc
              rustfmt
              clippy
              lua51Packages.luacheck
              statix
              deadnix
              ruff
              curl
              python3
              neovim
              skills
            ];
          };
        }
      );
      formatter = each (_: fmt: fmt.config.build.wrapper);
      packages = each (
        pkgs: _: {
          default = pkgs.rustPlatform.buildRustPackage {
            pname = "autopilot-nvim";
            version = (builtins.fromTOML (builtins.readFile ./Cargo.toml)).package.version;
            src = pkgs.lib.fileset.toSource {
              root = ./.;
              fileset = pkgs.lib.fileset.unions [
                ./Cargo.toml
                ./Cargo.lock
                ./src
              ];
            };
            cargoLock.lockFile = ./Cargo.lock;
            nativeBuildInputs = [
              pkgs.makeWrapper
              pkgs.pkg-config
            ];
            buildInputs = [ pkgs.aws-lc ];
            postInstall = ''
              wrapProgram "$out/bin/autopilot-nvim" --prefix PATH : ${pkgs.curl}/bin
            '';
          };
        }
      );
      checks = each (_: fmt: { formatting = fmt.config.build.check self; });
    };
}
