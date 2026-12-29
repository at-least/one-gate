# A trial, never landed: planted faults in Svelte and in React

`npm ci --ignore-scripts` here, in `lint/` and in `newer/`. `ONE_GATE_TOOLS` names the folder that one-gate unpacks its
tools into, `ONE_GATE_SOURCES` this repository's `Sources`.

- `app/` is the clean Svelte project, `strict/` the same written as `tools/wall.mjs` asks, `react/` the same in React.
- `tools/faults.py` holds each fault as an edit of the clean project, `tools/run.py` runs every tool on each.
- `tools/runtime.py` opens each planted project in a browser, after `run.py`, and tells where it acts otherwise.
- `tools/shadow.mjs` and `tools/lint-shadow.mjs` lint what svelte2tsx makes of a `.svelte`, told at its own lines.
