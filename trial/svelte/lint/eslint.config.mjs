// OneGate's rules, those ESLint and typescript-eslint have, and every rule of eslint-plugin-svelte but layout and SvelteKit's.
import { readFileSync } from "node:fs";
import svelte from "eslint-plugin-svelte";
import parser from "svelte-eslint-parser";
import tseslint from "typescript-eslint";
import { builtinRules } from "eslint/use-at-your-own-risk";

const held = JSON.parse(readFileSync(new URL("../tools/oxlint.json", import.meta.url), "utf8")).rules;
const rules = {};
const missing = [];
const ts = tseslint.plugin.rules;
for (const [name, how] of Object.entries(held)) {
  const bare = name.replace(/^typescript\//, "");
  if (name.startsWith("typescript/")) {
    if (ts[bare]) rules[`@typescript-eslint/${bare}`] = how; else missing.push(name);
  } else if (name.includes("/")) missing.push(name);
  else if (name === "no-unused-vars" || name === "no-useless-constructor" || name === "no-loop-func" || name === "no-shadow" || name === "no-unused-expressions" || name === "no-array-constructor" || name === "default-param-last" || name === "no-dupe-class-members" || name === "no-unused-private-class-members") rules[ts[name] ? `@typescript-eslint/${name}` : name] = how;
  else if (builtinRules.has(name)) rules[name] = how;
  else missing.push(name);
}
if (process.env.MISSING) console.error(`${missing.length} rules ESLint lacks: ${missing.join(" ")}`);
const own = {};
for (const [name, rule] of Object.entries(svelte.rules)) {
  const { extensionRule, deprecated, docs } = rule.meta;
  const kind = docs?.category;
  if (deprecated || extensionRule || kind === "Stylistic Issues" || kind === "SvelteKit" || kind === "System" || kind === "Experimental") continue;
  own[`svelte/${name}`] = "error";
}
if (process.env.MISSING) console.error(`svelte rules: ${Object.keys(own).join(" ")}`);
const plugins = { "@typescript-eslint": tseslint.plugin, svelte };
const project = { projectService: true, extraFileExtensions: [".svelte"], tsconfigRootDir: process.cwd() };
export default [
  { linterOptions: { reportUnusedDisableDirectives: "off" } },
  { files: ["**/*.ts", "**/*.tsx"], plugins, languageOptions: { parser: tseslint.parser, parserOptions: project }, rules },
  { files: ["**/*.svelte"], plugins, processor: "svelte/svelte", languageOptions: { parser, parserOptions: { ...project, parser: tseslint.parser } }, rules: { ...rules, ...own, "prefer-const": "off", "svelte/block-lang": ["error", { script: "ts" }] } },
  { files: ["**/*.svelte.ts"], plugins, languageOptions: { parser, parserOptions: { ...project, parser: tseslint.parser } }, rules: { ...rules, ...own, "prefer-const": "off", "svelte/block-lang": "off" } },
];
