// same.mjs <before> <after>: whether each .svelte compiles to the same program and the same drawn HTML text, before and after a layout
import { readFileSync, readdirSync } from "node:fs";
import { compile } from "svelte/compiler";
const [a, b] = process.argv.slice(2);
const made = (f) => { try { return compile(readFileSync(f, "utf8"), { generate: "client" }).js.code.replace(/\s+/g, " "); } catch (e) { return `refused: ${e.message.split("\n")[0]}`; } };
for (const f of readdirSync(a)) { const [x, y] = [made(`${a}/${f}`), made(`${b}/${f}`)]; console.log(`  ${f}: ${x === y ? "compiles to the same" : `differs (${x.length} and ${y.length} characters)${y.startsWith("refused") ? y : ""}`}`); }
