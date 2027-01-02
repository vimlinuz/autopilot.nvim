import { readFileSync, writeFileSync, cpSync } from "node:fs";

const read = (path) => readFileSync(path, "utf8");
const pages = new Map();
const anchors = new Map();
const slug = (title) =>
  title
    .toLowerCase()
    .replace(/[^\w -]/g, "")
    .replaceAll(" ", "-");

// Split the README at topic boundaries and keep its cross-references intact.
const starts = {
  Install: "install",
  Keymaps: "keymaps",
  Configuration: "configuration",
  "Choose a model by filetype": "providers",
  "Choosing a completion mode": "modes",
  "Context window": "context",
  "Sensitive files": "privacy",
  Troubleshooting: "troubleshooting",
  "Development and offline demo": "development",
};
let page;
for (const section of read("../README.md").split(/(?=^## )/m)) {
  const title = section.split("\n")[0].slice(3);
  if (starts[title]) page = starts[title];
  if (!page) continue;
  for (const [, heading] of section.matchAll(/^#+ (.+)$/gm))
    anchors.set(slug(heading), page);
  pages.set(page, (pages.get(page) || "") + section);
}
for (const name of [
  "events",
  "generation",
  "multiple-suggestions",
  "runtime",
]) {
  pages.set(name, read("../docs/" + name + ".md"));
}
const types = {
  string: "provider model mode endpoint binary",
  boolean: "auto_install auto_update stream",
  integer: "n_completions context_window debounce_ms throttle_ms",
  number: "context_ratio",
  function: "api_key",
  "boolean or table": "allow_sensitive_files",
  "boolean, string or table": "spinner",
  "string list": "exclude extra_sensitive_patterns",
  table:
    "stream_animation accept_animation model_picker models_by_filetype chat fim options mappings",
};
for (const [name, source] of pages) {
  let body = source
    .replace(/^## /, "# ")
    .replaceAll("[Back to top](#autopilotnvim)", "")
    .replaceAll("](docs/", "](")
    .replaceAll("](../README.md)", "](./)")
    .replace(/\]\((\.\.\/README\.md)?#([\w-]+)\)/g, (link, readme, id) => {
      if (!readme && !Object.values(starts).includes(name)) return link;
      const target = anchors.get(id);
      if (!target) throw Error("Unknown anchor " + id);
      return "](" + target + ".md#" + id + ")";
    });
  if (name === "configuration") {
    body = body.replace(/^\| `(\w+)` +\|/gm, (row, key) => {
      const type = Object.keys(types).find((t) =>
        types[t].split(" ").includes(key),
      );
      return type ? "| `" + key + "` *" + type + "* |" : row;
    });
  }
  writeFileSync("site/" + name + ".md", body);
}
cpSync("../docs/demos", "public/demos", { recursive: true });
