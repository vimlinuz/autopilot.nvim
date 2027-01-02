import { readFileSync } from "node:fs";
import type { Root } from "fumadocs-core/page-tree";

const groups = {
  "Getting started": {
    index: "Introduction",
    install: "Installation",
    keymaps: "Keymaps",
  },
  "Using Autopilot": {
    providers: "Providers & models",
    runtime: "Runtime commands",
    "multiple-suggestions": "Multiple suggestions",
    modes: "Completion modes",
    context: "Context window",
  },
  Reference: {
    configuration: "Configuration",
    generation: "Generation options",
    privacy: "Sensitive files & privacy",
    api: "Lua API",
    events: "Events & statusline",
  },
  Resources: { troubleshooting: "Troubleshooting", development: "Development" },
};
export const pages = Object.entries(groups).flatMap(([group, items]) =>
  Object.entries(items).map(([id, name]) => ({
    group,
    id,
    name,
    url: id === "index" ? "/" : "/" + id + "/",
    body: readFileSync(
      (id === "index" || id === "api" ? "site/" : "../docs/") + id + ".md",
      "utf8",
    ),
  })),
);
export const tree: Root = {
  name: "Autopilot",
  children: Object.keys(groups).map((name) => ({
    type: "folder",
    name,
    defaultOpen: true,
    children: pages
      .filter((p) => p.group === name)
      .map(({ name, url }) => ({ type: "page", name, url })),
  })),
};
