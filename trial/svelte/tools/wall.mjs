// wall.mjs <file.svelte>…: refuses a .svelte file that holds more than markup, props, $derived and calls of functions
// imported from a .ts file. The tree is the Svelte compiler's own, so script and markup are read alike.
import { readFileSync } from "node:fs";
import { parse } from "svelte/compiler";

const findings = [];
const calls = new Set(["$props", "$derived", "$props.id"]);

function rootOf(node) {
  let at = node;
  while (at.type === "MemberExpression" || at.type === "ChainExpression" || at.type === "CallExpression") {
    at = at.object ?? at.expression ?? at.callee;
  }
  return at.type === "Identifier" ? at.name : undefined;
}

function nameOf(callee) {
  return callee.type === "Identifier" ? callee.name : callee.type === "MemberExpression" && !callee.computed ? `${nameOf(callee.object)}.${callee.property.name}` : "?";
}

for (const file of process.argv.slice(2)) {
  const source = readFileSync(file, "utf8");
  const tell = (node, rule, message) => {
    const line = source.slice(0, node.start).split("\n").length;
    findings.push({ file, line, rule, message });
  };
  let tree;
  try {
    tree = parse(source, { modern: true, filename: file });
  } catch (error) {
    findings.push({ file, line: error.start?.line ?? 0, rule: "parse", message: error.message });
    continue;
  }
  // the names a call may start from: imported ones, props, and what a call of an imported function gave
  const known = new Set(["String", "event"]);
  const isAllowedValue = (init) =>
    init?.type === "CallExpression" && (calls.has(nameOf(init.callee)) || known.has(rootOf(init.callee) ?? ""));
  const namesIn = (pattern) => {
    if (pattern.type === "Identifier") return [pattern.name];
    if (pattern.type === "ObjectPattern") return pattern.properties.flatMap((p) => namesIn(p.value ?? p.argument));
    if (pattern.type === "AssignmentPattern") return namesIn(pattern.left);
    if (pattern.type === "ArrayPattern") return pattern.elements.filter(Boolean).flatMap(namesIn);
    return [];
  };
  for (const script of [tree.module, tree.instance]) {
    if (!script) continue;
    if (!script.attributes.some((a) => a.name === "lang" && a.value[0]?.data === "ts")) tell(script, "lang", 'write <script lang="ts">');
    for (const statement of script.content.body) {
      if (statement.type === "ImportDeclaration") {
        for (const s of statement.specifiers) known.add(s.local.name);
      } else if (statement.type === "VariableDeclaration") {
        for (const d of statement.declarations) {
          if (isAllowedValue(d.init)) {
            for (const n of namesIn(d.id)) known.add(n);
            // a value taken out of a call's answer, or read out of a prop, no longer follows it
            if (d.id.type !== "Identifier" && nameOf(d.init.callee) !== "$props") tell(d, "destructured", "read it where it is shown: what is taken out of it no longer follows it");
          } else tell(d, "value", "make it in a .ts file, or $derived");
        }
      } else if (!["TSInterfaceDeclaration", "TSTypeAliasDeclaration"].includes(statement.type)) {
        tell(statement, "statement", `${statement.type} stands in a .ts file`);
      }
    }
  }
  const walk = (node, inScript) => {
    if (node === null || typeof node !== "object") return;
    if (Array.isArray(node)) { for (const n of node) walk(n, inScript); return; }
    if (typeof node.type !== "string") { for (const [k, v] of Object.entries(node)) if (k !== "metadata") walk(v, inScript); return; }
    switch (node.type) {
      case "AwaitBlock": case "AwaitExpression": tell(node, "await", "wait in a .ts file"); break;
      case "HtmlTag": tell(node, "html", "{@html} draws a string as HTML"); break;
      case "TSAsExpression": if (source.slice(node.end - 5, node.end) !== "const") tell(node, "as", "no as"); break;
      case "TSNonNullExpression": tell(node, "non-null", "no !"); break;
      case "TSAnyKeyword": tell(node, "any", "no any"); break;
      case "AssignmentExpression": case "UpdateExpression": tell(node, "write", "a write stands in a .ts file"); break;
      case "ArrowFunctionExpression": case "FunctionExpression": {
        if (node.async) tell(node, "async", "async stands in a .ts file");
        const one = node.body.type === "BlockStatement" && node.body.body.length === 1 && node.body.body[0].type === "ExpressionStatement" ? node.body.body[0].expression : undefined;
        if (one?.type !== "CallExpression") tell(node, "handler", "write { onecall(…); }: a handler is one call of an imported function, in braces");
        break;
      }
      case "EachBlock":
        if (!node.key) tell(node, "each-key", "write (item.id) after the item");
        else if (node.index && rootOf(node.key) === node.index) tell(node, "each-key", "the key is the index");
        break;
      case "CallExpression":
        if (!calls.has(nameOf(node.callee)) && !known.has(rootOf(node.callee) ?? "")) {
          // a method of a value the markup names, `note.title.trim()`, starts from no global
          const root = rootOf(node.callee);
          if (root === undefined || root in globalThis || root.startsWith("$") || node.callee.type === "Identifier") tell(node, "call", `${nameOf(node.callee)} is imported from no .ts file`);
        }
        break;
      case "SnippetBlock": known.add(node.expression.name); break;
      default:
    }
    for (const [k, v] of Object.entries(node)) if (k !== "metadata" && k !== "loc") walk(v, inScript);
  };
  walk(tree.instance?.content, true);
  walk(tree.fragment, false);
}
for (const f of findings) console.log(JSON.stringify(f));
