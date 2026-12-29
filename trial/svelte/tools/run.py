"""run.py [<id><form>…]: plants each fault alone in a copy of the clean project and runs every tool on it. What a tool says of the
clean project is taken off. Writes results/<id><form>.json and prints a line for each."""
import collections, concurrent.futures, json, os, pathlib, re, shutil, subprocess, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from faults import F
S = pathlib.Path(__file__).resolve().parent.parent
T = os.environ["ONE_GATE_TOOLS"]  # the folder one-gate unpacks its tools into
TSC = f"{T}/typescript-7.0.2/unpacked/package/lib/tsc"
BIOME = f"{T}/biome-2.6.11/unpacked/biome-linux-x64"
SG = f"{T}/ast-grep-0.51.4/unpacked/package/ast-grep"
SOURCE = pathlib.Path(os.environ["ONE_GATE_SOURCES"], "OneGate/TypeScriptRules.swift").read_text()
ONE = re.search(r'\.map \{ language in\n  """\n(.*?)\n  """', SOURCE, re.S)[1]
AG = "\n---\n".join(re.sub(r"^  ", "", ONE, flags=re.M).replace("\\(language.lowercased())", l.lower()).replace("\\(language)", l) for l in ["TypeScript", "Tsx", "JavaScript"])

def go(words, cwd, **env):
    p = subprocess.run(words, cwd=cwd, capture_output=True, text=True, env={**os.environ, "NO_COLOR": "1", **env}, timeout=120)
    return p.returncode, p.stdout, p.stderr

def ox(d, files, config="oxlint.json"):
    _, out, err = go([str(S / "tools/ox.sh"), "held", *files], d, OXCONFIG=str(S / "tools" / config))
    r = json.loads(out[out.index("{"):])
    return [(x["filename"], x["labels"][0]["span"]["line"] if x["labels"] else 0, x.get("code") or "parse", x["message"]) for x in r["diagnostics"]]

def tsc(d, words):
    _, out, err = go([*words, "-p", ".", "--pretty", "false"], d)
    return [(m[1], int(m[2]), m[3], m[4]) for m in re.finditer(r"^(\S+?)\((\d+),\d+\): error (TS\d+): (.*)", out, re.M) if "node_modules" not in m[1]]

def lines(out): return [json.loads(l) for l in out.splitlines() if l.startswith("{")]

def astgrep(d, files):
    (d / "sgconfig.yml").write_text('ruleDirs: []\nlanguageGlobs:\n  html: ["*.svelte"]\n')
    _, out, err = go([SG, "scan", "--config", "sgconfig.yml", "--inline-rules", AG, "--json=compact", *files], d)
    return [(x["file"], x["range"]["start"]["line"] + 1, x["ruleId"], x["message"]) for x in json.loads(out)]

def biome(d, files):
    c = json.loads((S / "tools/biome.json").read_text())
    c["html"] = {"formatter": {"enabled": True}, "experimentalFullSupportEnabled": True}
    (d / "biome.json").write_text(json.dumps(c))
    report = d / "report.json"
    go([BIOME, "check", "--max-diagnostics=none", "--reporter=json", f"--reporter-file={report}", *files], d)
    r = json.loads(report.read_text())
    (d / "biome.json").unlink()
    return [((x.get("location") or {}).get("path") or "?", ((x.get("location") or {}).get("start") or {}).get("line", 0), x["category"], x["message"]) for x in r["diagnostics"] if x["category"] not in ("format", "assist/source/organizeImports")]

def svelte_tools(d, name):
    files = sorted(f"src/{p.name}" for p in (d / "src").iterdir() if p.suffix in (".ts", ".svelte"))
    dots = [f for f in files if f.endswith(".svelte")]
    got = {}
    _, out, err = go([str(S / "node_modules/.bin/svelte-check"), "--tsconfig", "./tsconfig.json", "--output", "machine-verbose", "--fail-on-warnings"], d)
    got["svelte-check"] = [(x["filename"], x["start"]["line"] + 1, f'{x.get("source", "")}:{x.get("code", "")}', x["message"]) for l in out.splitlines() if (i := l.find("{")) > 0 and (x := json.loads(l[i:])) and x["type"] in ("ERROR", "WARNING")]
    got["tsc 7.0.2"] = tsc(d, [TSC])
    got["oxlint raw"] = ox(d, files)
    _, out, err = go(["node", str(S / "tools/lint-shadow.mjs"), str(d)], d)
    got["oxlint shadow"] = [(x["file"], x["line"], x["rule"], x["message"]) for x in lines(out)]
    e = S / "lint/work" / name
    shutil.rmtree(e, ignore_errors=True)
    shutil.copytree(d / "src", e / "src")
    shutil.copy(S / "tools/tsconfig-eslint.json", e / "tsconfig.json")
    code, out, err = go([str(S / "lint/node_modules/.bin/eslint"), "-c", str(S / "lint/eslint.config.mjs"), "--format=json", "src"], e)
    got["eslint"] = [(os.path.relpath(r["filePath"], e), m.get("line", 0), m["ruleId"] or "parse", m["message"]) for r in json.loads(out) for m in r["messages"]] if out else [("?", 0, "crash", err[:300])]
    got["ast-grep"] = astgrep(d, files)
    got["biome"] = biome(d, files + ["src/app.css"])
    code, out, err = go([str(S / "node_modules/.bin/vite"), "build", "--logLevel", "error"], d)
    got["vite build"] = [("?", 0, "failed", (out + err)[:500])] if code else []
    _, out, err = go(["node", str(S / "tools/wall.mjs"), *dots], d)
    got["wall"] = [(x["file"], x["line"], x["rule"], x["message"]) for x in lines(out)]
    return got

def react_tools(d, name):
    files = sorted(f"src/{p.name}" for p in (d / "src").iterdir() if p.suffix in (".ts", ".tsx"))
    return {"tsc 7.0.2": tsc(d, [TSC]), "oxlint raw": ox(d, files), "ast-grep": astgrep(d, files), "biome": biome(d, files + ["src/app.css"])}

def work(name, form, edits):
    d = S / "work" / name
    shutil.rmtree(d, ignore_errors=True)
    shutil.copytree(S / ("react" if form == "R" else "app"), d, ignore=shutil.ignore_patterns("dist", ".shadow"))
    for file, old, new in edits:
        p = d / "src" / file
        t = p.read_text()
        assert t.count(old) >= 1, f"{name}: {file} holds no {old!r}"
        p.write_text(t.replace(old, new, 1))
    return (react_tools if form == "R" else svelte_tools)(d, name)

if __name__ == "__main__":
    (S / "results").mkdir(exist_ok=True)
    wanted = sys.argv[1:]
    clean = {"T": work("cleanS", "T", ()), "R": work("cleanR", "R", ())}
    clean["S"] = clean["T"]
    for k in "TR":
        for tool, found in clean[k].items():
            print(f"clean {k} {tool}: {len(found)}", *[f"\n    {x}" for x in found if tool != "wall"])
    def one(x):
        i, form, what, edits = x
        got = work(i + form, form, edits)
        new = {}
        for tool, found in got.items():
            left = collections.Counter((a, c, m) for a, _, c, m in clean[form][tool])
            for a, l, c, m in found:
                if left[(a, c, m)] > 0: left[(a, c, m)] -= 1
                else: new.setdefault(tool, []).append((a, l, c, m))
        (S / "results" / f"{i}{form}.json").write_text(json.dumps({"id": i, "form": form, "what": what, "found": new}))
        return x, new
    todo = [x for x in F if not wanted or x[0] + x[1] in wanted]
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        for (i, form, what, _), new in pool.map(one, todo):
            print(f"## {i}{form} {what}")
            for tool, found in new.items():
                for a, l, c, m in found: print(f"   {tool}: {a}:{l} {c} {m.splitlines()[0][:110]}")
