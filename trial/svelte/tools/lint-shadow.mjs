// lint-shadow.mjs <project> [held|newer]: oxlint, type-aware, over what shadow.mjs makes, each finding told at its place
// in the .svelte file. One that stands in what svelte2tsx added has no such place and is dropped: they are counted.
import { spawnSync } from "node:child_process";
import { readFileSync, readdirSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { originalPositionFor, TraceMap } from "@jridgewell/trace-mapping";

const here = dirname(fileURLToPath(import.meta.url));
const project = resolve(process.argv[2]);
const made = spawnSync("node", [join(here, "shadow.mjs"), project], { encoding: "utf8" });
if (made.status !== 0) {
  console.log(JSON.stringify({ file: "?", line: 0, rule: "svelte2tsx", message: made.stderr.slice(0, 600) }));
  process.exit(1);
}
const shadow = join(project, ".shadow");
const maps = JSON.parse(readFileSync(join(shadow, "maps.json"), "utf8"));
const files = readdirSync(join(shadow, "src")).filter((f) => /\.tsx?$/.test(f)).map((f) => `src/${f}`);
// what svelte2tsx makes of right markup: each expression a statement, each binding of an each block a let
const config = JSON.parse(readFileSync(join(here, "oxlint-shadow.json"), "utf8"));
config.overrides.push({ files: Object.keys(maps).map((f) => `**/${f}`), rules: { "no-unused-expressions": "off", "prefer-const": "off" } });
writeFileSync(join(shadow, "oxlint.json"), JSON.stringify(config));
const run = spawnSync(join(here, "ox.sh"), [process.argv[3] ?? "held", ...files], {
  cwd: shadow, encoding: "utf8", maxBuffer: 1 << 28, env: { ...process.env, OXCONFIG: join(shadow, "oxlint.json") },
});
const report = JSON.parse(run.stdout.slice(run.stdout.indexOf("{")));
let dropped = 0;
const cached = new Map();
for (const d of report.diagnostics) {
  const span = d.labels[0]?.span ?? { line: 1, column: 1 };
  let { line, column } = span;
  let file = d.filename;
  const map = maps[file];
  if (map) {
    if (!cached.has(file)) {
      cached.set(file, {
        trace: new TraceMap(map.map),
        code: readFileSync(join(shadow, file), "utf8").split("\n"),
        source: readFileSync(join(project, map.source), "utf8").split("\n"),
      });
    }
    const { trace, code, source } = cached.get(file);
    const at = originalPositionFor(trace, { line, column: column - 1 });
    const token = /^(?:[\w$]+|.)/.exec(code[line - 1].slice(column - 1))?.[0] ?? "";
    if (at.line === null || token === "" || !source[at.line - 1].startsWith(token, at.column)) {
      dropped += 1;
      if (process.env.DROPPED) console.error(`dropped ${file}:${line} ${d.code} ${d.message.slice(0, 80)}`);
      continue;
    }
    // $props() is declared to give any, whatever type is written beside it
    if (d.code?.includes("no-unsafe-assignment") && code.slice(line - 1, line + 20).join(" ").match(/^[^;]*= \$props\(\)/)) {
      dropped += 1;
      continue;
    }
    ({ line, column } = { line: at.line, column: at.column + 1 });
    file = map.source;
  }
  console.log(JSON.stringify({ file, line, column, rule: d.code, message: d.message }));
}
console.error(`${dropped} findings in made code dropped`);
