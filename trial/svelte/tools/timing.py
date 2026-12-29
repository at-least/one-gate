"""timing.py: each tool on the small project and on 40 components, one at a time, five runs each: the median, the slowest,
its exit status and how many lines it printed."""
import os, pathlib, statistics, subprocess, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from run import AG, BIOME, S, SG, TSC
BIN = S / "node_modules/.bin"


def words(tool, d):
    files = sorted(f"src/{p.name}" for p in (d / "src").iterdir() if p.suffix in (".ts", ".tsx", ".svelte"))
    dots = [f for f in files if f.endswith(".svelte")]
    lint = S / "lint/work" / ("cleanS" if d.name == "app" else d.name)
    return {
        "svelte-check 4.8.2": ([BIN / "svelte-check", "--tsconfig", "./tsconfig.json", "--fail-on-warnings"], d),
        "tsc 7.1.2 --runExternalCode": ([BIN / "tsc", "-p", ".", "--runExternalCode"], d),
        "tsc 7.0.2": ([TSC, "-p", "."], d),
        "oxlint raw": ([S / "tools/ox.sh", "held", *files], d),
        "svelte2tsx alone": (["node", S / "tools/shadow.mjs", d], d),
        "svelte2tsx + oxlint + mapping": (["node", S / "tools/lint-shadow.mjs", d], d),
        "ESLint, type-aware": ([S / "lint/node_modules/.bin/eslint", "-c", S / "lint/eslint.config.mjs", "src"], lint),
        "ast-grep": ([SG, "scan", "--inline-rules", AG, "--json=compact", *files], d),
        "Biome, layout with html": ([BIOME, "check", f"--config-path={S}/tools/biome-html.json", "--max-diagnostics=none", *files], d),
        "Prettier, layout": ([S / "lint/node_modules/.bin/prettier", "--config", S / "lint/prettier.json", "--ignore-path", "/dev/null", "--check", *[d / f for f in dots]], S / "lint"),
        "wall": (["node", S / "tools/wall.mjs", *dots], d),
        "compileModule warnings": (["node", S / "tools/modules.mjs", "."], d),
    }[tool]


SVELTE = ["svelte-check 4.8.2", "tsc 7.1.2 --runExternalCode", "tsc 7.0.2", "oxlint raw", "svelte2tsx alone", "svelte2tsx + oxlint + mapping", "ESLint, type-aware", "ast-grep", "Biome, layout with html", "Prettier, layout", "wall", "compileModule warnings"]
REACT = ["tsc 7.0.2", "oxlint raw", "ast-grep", "Biome, layout with html"]
for folder, tools in (("app", SVELTE), ("large", SVELTE), ("react", REACT), ("largeR", REACT)):
    for tool in tools:
        command, cwd = words(tool, S / folder)
        took = []
        for _ in range(5):
            t = time.monotonic()
            p = subprocess.run([str(w) for w in command], cwd=cwd, capture_output=True, text=True, env={**os.environ, "NO_COLOR": "1"}, timeout=120)
            took.append(time.monotonic() - t)
        print(f"{folder:7} {tool:32} median {statistics.median(took):6.2f} s, slowest {max(took):6.2f} s, exit {p.returncode}, {len(p.stdout.splitlines())} lines | {(p.stdout + p.stderr).strip().splitlines()[-1][:110] if (p.stdout + p.stderr).strip() else ''}", flush=True)
