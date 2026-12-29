// shadow.mjs <project> [<dir>]: writes each .svelte of <project>/src as svelte2tsx makes it, X.svelte.ts, beside a copy
// of each .ts, into <project>/.shadow, with a tsconfig, and a map of each made file in <project>/.shadow/maps.json.
import { cpSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join, resolve } from "node:path";
import { createTsgoFacade, svelte2tsx } from "svelte2tsx/tsgo";

const project = resolve(process.argv[2]);
const to = join(project, ".shadow");
rmSync(to, { recursive: true, force: true });
mkdirSync(join(to, "src"), { recursive: true });
const maps = {};
const typescript = await createTsgoFacade();
for (const name of readdirSync(join(project, "src"))) {
  const from = join(project, "src", name);
  if (!name.endsWith(".svelte")) {
    cpSync(from, join(to, "src", name));
    continue;
  }
  const { code, map } = await svelte2tsx(readFileSync(from, "utf8"), {
    filename: from,
    isTsFile: true,
    typescript,
    mode: "ts",
    version: "5.63.0",
  });
  writeFileSync(join(to, "src", `${name}.ts`), code);
  maps[`src/${name}.ts`] = { source: `src/${name}`, map: JSON.parse(map.toString()) };
}
typescript.dispose();
writeFileSync(join(to, "maps.json"), JSON.stringify(maps));
const shims = dirname(createRequire(import.meta.url).resolve("svelte2tsx/package.json"));
const config = JSON.parse(readFileSync(join(project, "tsconfig.json"), "utf8"));
delete config.contentMappers;
// Svelte types an event's handler `=> any`, which takes one that gives a promise: here it is `=> void`, as React's is
const elements = readFileSync(createRequire(import.meta.url).resolve("svelte/package.json").replace("package.json", "elements.d.ts"), "utf8");
const strict = elements.replace(/^\) => any;$/m, ") => void;");
if (strict === elements) throw new Error("svelte/elements.d.ts no longer types EventHandler as `) => any;`");
writeFileSync(join(to, "elements.d.ts"), strict);
config.compilerOptions.paths = { ...config.compilerOptions.paths, "svelte/elements": ["./elements.d.ts"] };
config.compilerOptions.types = ["svelte", "vite/client"];
config.include = ["src", join(shims, "svelte-shims-v4.d.ts"), join(shims, "svelte-jsx-v4.d.ts")];
writeFileSync(join(to, "tsconfig.json"), JSON.stringify(config));
