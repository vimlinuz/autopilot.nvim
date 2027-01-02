{
  projectRootFile = "flake.nix";
  settings.global.excludes = [
    # Release Please generates Markdown with its own formatting.
    "CHANGELOG.md"
    ".release-please-manifest.json"
    "website/.next/**"
    "website/out/**"
    "website/node_modules/**"
    "website/next-env.d.ts"
  ];
  programs = {
    nixfmt.enable = true;
    rustfmt.enable = true;
    stylua.enable = true;
    prettier.enable = true;
    ruff-format.enable = true;
  };
}
