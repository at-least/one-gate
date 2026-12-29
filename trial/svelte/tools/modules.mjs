// modules.mjs <dir>…: what the Svelte compiler warns of in each .svelte.ts, its types stripped by node first
import { readFileSync, readdirSync } from "node:fs";
import { stripTypeScriptTypes } from "node:module";
import { compileModule } from "svelte/compiler";
for (const dir of process.argv.slice(2)) for (const f of readdirSync(`${dir}/src`).filter((n) => n.endsWith(".svelte.ts"))) {
  const { warnings } = compileModule(stripTypeScriptTypes(readFileSync(`${dir}/src/${f}`, "utf8")), { filename: f, dev: true });
  console.log(dir.split("/").pop(), f, warnings.length ? warnings.map((w) => `${w.start.line} ${w.code}`).join("; ") : "-");
}
