# Documentation site

Use Node 26 and run these commands from `website/`.

```sh
npm ci
npm run dev
```

Edit the guides in `docs/*.md`. Each filename matches its route in `website/app/docs.ts`. Register new pages there to include them in navigation and search. Link between guides with relative Markdown links such as `[Keymaps](keymaps.md)`. The preparation script copies recordings from `docs/demos/` when the site starts or builds.

Edit the introduction and API reference in `site/index.md` and `site/api.md`.

Open `http://localhost:3000/autopilot.nvim/` in development. Run `npm run build` to generate the static site in `out/`. Serve this directory under `/autopilot.nvim/` when testing the export. The Next.js App Router renders Markdown at build time with Fumadocs and Tailwind CSS. Search runs in the browser.

In the repository's Settings → Pages, choose **GitHub Actions** as the source. The Documentation workflow builds pull requests and deploys from main to https://vimlinuz.github.io/autopilot.nvim/. Run it manually on main to redeploy.

## Checks

The repository's `nix develop` shell includes Node 26. Run `npm ci` in `website/` after cloning or changing the lockfile. Run `npm run check` there to lint JavaScript, TypeScript, React, Next.js, accessibility and CSS with Oxlint and Stylelint, then generate route types and run TypeScript. The Documentation workflow runs these checks before building. The repository pre-commit hook checks the staged snapshot when website files change.

From the repository root, run `nix fmt -- website` to format with treefmt and Prettier. Use `nix fmt -- --fail-on-change website` to return a failing exit code if formatting changes files.
