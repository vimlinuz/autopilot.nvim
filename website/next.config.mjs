import { createMDX } from "fumadocs-mdx/next";

export default createMDX()({
  output: "export",
  basePath: "/autopilot.nvim",
  trailingSlash: true,
  images: { unoptimized: true },
});
