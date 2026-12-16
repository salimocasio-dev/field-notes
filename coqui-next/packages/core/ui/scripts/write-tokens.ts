import { writeFileSync } from "node:fs";
import path from "node:path";
import { renderTokensCss } from "./tokens-css.ts";

const target = path.resolve(import.meta.dirname, "../src/tokens/tokens.css");
writeFileSync(target, renderTokensCss());
console.log(`wrote ${path.relative(process.cwd(), target)}`);
