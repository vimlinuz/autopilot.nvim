{
  projectRootFile = "flake.nix";
  programs = {
    nixfmt.enable = true;
    rustfmt.enable = true;
    stylua.enable = true;
    prettier.enable = true;
    ruff-format.enable = true;
  };
}
