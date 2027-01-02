# Documentation site

Use Node 24 and run these commands from `website/`.

```sh
npm ci
npm run dev
```

Edit the repository README and `docs/*.md` for the guides. Restart the dev command after editing those sources. The preparation script splits the README by heading, rewrites links, adds option types and copies recordings. Keep the heading map and option types in `prepare.mjs` in sync with new topics and Lua settings.

Edit the introduction and API reference in `site/index.md` and `site/api.md`. Other Markdown files in that directory are generated.

Open `http://localhost:3000/autopilot.nvim/` in development. Run `npm run build` to generate the static site in `out/`. Serve this directory under `/autopilot.nvim/` when testing the export. The Next.js App Router renders Markdown at build time with Fumadocs and Tailwind CSS. Search runs in the browser.

In the repository's Settings → Pages, choose **GitHub Actions** as the source. The Documentation workflow builds pull requests and deploys from main to https://vimlinuz.github.io/autopilot.nvim/. Run it manually on main to redeploy.

## Checks

The repository's `nix develop` shell includes Node 24. Run `npm ci` in `website/` after cloning or changing the lockfile. Run `npm run check` there to lint JavaScript, TypeScript, React, Next.js, accessibility and CSS with Oxlint and Stylelint, then generate route types and run TypeScript. The Documentation workflow runs these checks before building. The repository pre-commit hook checks the staged snapshot when website files change.

From the repository root, run `nix fmt -- website` to format with treefmt and Prettier. Use `nix fmt -- --fail-on-change website` to return a failing exit code if formatting changes files.
