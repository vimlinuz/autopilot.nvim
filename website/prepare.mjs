import { cpSync } from "node:fs";

cpSync("../docs/demos", "public/demos", { recursive: true });
