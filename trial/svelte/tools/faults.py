"""Each fault: (id, form, what, edits), an edit (file, old, new) of the clean project. T the .svelte file, S beside it, R React."""
APP, ROW, STATE, REDUCE = "App.svelte", "NoteRow.svelte", "notes.svelte.ts", "notes.ts"
RA, RR, RS = "App.tsx", "NoteRow.tsx", "useNotes.ts"
SCRIPT_APP = '  let query = $state("");\n'
SCRIPT_ROW = '  const changed = $derived(draft !== "" && draft !== note.title);\n'
IMPORT_ROW = '  import type { Note } from "./notes.ts";\n'
IMPORT_APP = '  import type { Filter } from "./notes.ts";\n'
P = "  <p>{note.summary}</p>\n"
RP = "      <p>{note.summary}</p>\n"
RCHANGED = '  const changed = draft !== "" && draft !== note.title;\n'
RQ = '  const [query, setQuery] = useState("");\n'
SRUN = "  return {\n    get notes()"
RRUN = "  return {\n    notes: shown"
SAVE_IMPORT = '  import { saveTitle } from "./api.ts";\n'
RSAVE_IMPORT = 'import { saveTitle } from "./api.ts";\n'
RNOTE = 'import type { Note } from "./notes.ts";\n'
def after(t, more): return (t, t + more)
def before(t, more): return (t, more + t)
F = []
def f(i, form, what, *edits): F.append((i, form, what, edits))

# 1 a promise not awaited, in a handler written in the markup
f("1a", "T", "handler { call(); }", (ROW, *after(IMPORT_ROW, SAVE_IMPORT)), (ROW, "      onremove(note.id);\n    }}>Remove", "      saveTitle(note.id, draft);\n    }}>Remove"))
f("1a", "R", "handler { call(); }", (RR, *after(RNOTE, RSAVE_IMPORT)), (RR, "          onremove(note.id);\n", "          saveTitle(note.id, draft);\n"))
f("1b", "T", "handler () => call()", (ROW, *after(IMPORT_ROW, SAVE_IMPORT)), (ROW, "onclick={save}", "onclick={() => saveTitle(note.id, draft)}"))
f("1b", "R", "handler () => call()", (RR, *after(RNOTE, RSAVE_IMPORT)), (RR, "onClick={save}", "onClick={() => saveTitle(note.id, draft)}"))
f("1c", "T", "handler async () => { await … }", (ROW, *after(IMPORT_ROW, SAVE_IMPORT)), (ROW, "onclick={save}", "onclick={async () => {\n    await saveTitle(note.id, draft);\n  }}"))
f("1c", "R", "handler async () => { await … }", (RR, *after(RNOTE, RSAVE_IMPORT)), (RR, "onClick={save}", "onClick={async () => {\n        await saveTitle(note.id, draft);\n      }}"))
f("1a", "S", "listener { call(); }", (STATE, *before(SRUN, '  document.querySelector("form")?.addEventListener("submit", () => {\n    saveTitle("a", "b");\n  });\n\n')))
f("1b", "S", "listener () => call()", (STATE, *before(SRUN, '  document.querySelector("form")?.addEventListener("submit", () => saveTitle("a", "b"));\n\n')))
# 2 in a function of <script>
f("2", "T", "floating in a function", (ROW, *after(IMPORT_ROW, SAVE_IMPORT)), (ROW, "    onsave(note.id, draft);\n", "    saveTitle(note.id, draft);\n    onsave(note.id, draft);\n"))
f("2", "S", "floating in a function", (STATE, "      void run(async () => {\n        await", "      run(async () => {\n        await"))
f("2", "R", "floating in a function", (RR, *after(RNOTE, RSAVE_IMPORT)), (RR, "    onsave(note.id, draft);\n", "    saveTitle(note.id, draft);\n    onsave(note.id, draft);\n"))
# 3 as
f("3a", "T", "as in <script>", (ROW, *after(SCRIPT_ROW, '  const first = $derived((note as { title: "x" }).title);\n')), (ROW, P, "  <p>{note.summary}{first}</p>\n"))
f("3b", "T", "as in the markup", (ROW, P, '  <p>{(note as { summary: "x" }).summary}</p>\n'))
f("3a", "S", "as", (REDUCE, "      return action.notes;", "      return action.notes as Note[];"))
f("3a", "R", "as in the function", (RR, *after(RCHANGED, '  const first = (note as { title: "x" }).title;\n')), (RR, RP, "      <p>{note.summary}{first}</p>\n"))
f("3b", "R", "as in the markup", (RR, RP, '      <p>{(note as { summary: "x" }).summary}</p>\n'))
# 4 !
f("4a", "T", "! in <script>", (ROW, "    field?.focus();", "    field!.focus();"))
f("4b", "T", "! in the markup", (ROW, P, "  <p>{note.image!.length}</p>\n"))
f("4a", "S", "!", (REDUCE, "      return action.notes;", "      return [action.notes[0]!];"))
f("4a", "R", "! in the function", (RR, "    field.current?.focus();", "    field.current!.focus();"))
f("4b", "R", "! in the markup", (RR, RP, "      <p>{note.image!.length}</p>\n"))
# 5 any from JSON.parse
f("5a", "T", "any in <script>", (ROW, *after(SCRIPT_ROW, "  const extra = $derived(JSON.parse(note.summary));\n")), (ROW, P, "  <p>{extra.text}</p>\n"))
f("5b", "T", "any in the markup", (ROW, P, "  <p>{JSON.parse(note.summary).text}</p>\n"))
f("5a", "S", "any", ("api.ts", "  const body: unknown = await response.json();\n", "  const body = JSON.parse(await response.text());\n"))
f("5a", "R", "any in the function", (RR, *after(RCHANGED, "  const extra = JSON.parse(note.summary);\n")), (RR, RP, "      <p>{extra.text}</p>\n"))
f("5b", "R", "any in the markup", (RR, RP, "      <p>{JSON.parse(note.summary).text}</p>\n"))
# 6 a switch with a case missing
SW = '{0}function told(filter: Filter): void {{\n{0}  switch (filter) {{\n{0}    case "all":\n{0}      console.log("all");\n{0}      break;\n{0}    case "open":\n{0}      console.log("open");\n{0}      break;\n{0}  }}\n{0}}}\n'
f("6a", "T", "switch in <script>", (APP, *after(SCRIPT_APP, "\n" + SW.format("  "))), (APP, "      list.load(query);", "      list.load(query);\n      told(list.filter);"))
f("6b", "T", "{#if} chain in the markup", (APP, "    <button type=\"submit\"", '    {#if list.filter === "all"}all{:else if list.filter === "open"}open{/if}\n    <button type="submit"'))
f("6a", "S", "switch", (REDUCE, *before("export function reduce", "export " + SW.format("") + "\n")))
f("6a", "R", "switch in the function", (RA, *after(RQ, "\n" + SW.format("  "))), (RA, "          list.load(query);", "          list.load(query);\n          told(list.filter);"), (RA, *before('import { useNotes }', 'import type { Filter } from "./notes.ts";\n')))
f("6b", "R", "?: chain in the markup", (RA, "        <button type=\"submit\"", '        {list.filter === "all" && "all"}\n        {list.filter === "open" && "open"}\n        <button type="submit"'))
# 7 to 9 props
MOUNT = '  const target = document.querySelector("li");\n  if (target !== null) {{\n    mount(NoteRow, {{\n      target,\n      props: {{ {0} }},\n    }});\n  }}\n\n'
def mounted(props): return ((STATE, *before('import { type Action', 'import { mount } from "svelte";\nimport NoteRow from "./NoteRow.svelte";\n')), (STATE, *before(SRUN, "  const note: Note = { id: \"a\", title: \"b\", summary: \"c\", image: undefined, done: false };\n  const onsave = (): void => {};\n  const onremove = (): void => {};\n" + MOUNT.format(props))))
f("7", "T", "required prop left out", (APP, "        position={index + 1}\n", ""), (APP, "as note, index (note.id)", "as note (note.id)"))
f("7", "S", "mount(), prop left out", *mounted("note, onsave, onremove"))
f("7", "R", "required prop left out", (RA, "            position={index + 1}\n", ""), (RA, "(note, index)", "(note)"))
f("8", "T", "prop of the wrong type", (APP, "position={index + 1}", "position={String(index + 1)}"))
f("8", "S", "mount(), wrong type", *mounted('note, position: "1", onsave, onremove'))
f("8", "R", "prop of the wrong type", (RA, "position={index + 1}", "position={String(index + 1)}"))
f("9", "T", "misspelt prop (optional one)", (APP, "        position={index + 1}\n", '        position={index + 1}\n        lable="Name"\n'))
f("9", "S", "mount(), misspelt", *mounted('note, position: 1, lable: "Name", onsave, onremove'))
f("9", "R", "misspelt prop (optional one)", (RA, "            position={index + 1}\n", '            position={index + 1}\n            lable="Name"\n'))
# 10 possibly undefined in the markup
f("10a", "T", "a member of it read", (ROW, P, "  <p>{note.image.length}</p>\n"))
f("10b", "T", "printed in a template", (ROW, P, "  <p>{`${note.summary} ${note.image}`}</p>\n"))
f("10c", "T", "printed inside an attribute's text", (ROW, "<li class", '<li title="of {note.image}" class'))
f("10a", "S", "a member of it read", (REDUCE, "note.id !== action.id);", "note.id !== action.id && note.image.length > 0);"))
f("10a", "R", "a member of it read", (RR, RP, "      <p>{note.image.length}</p>\n"))
f("10b", "R", "printed in a template", (RR, RP, "      <p>{`${note.summary} ${note.image}`}</p>\n"))
# 11 a plain let shown
f("11a", "T", "let, bound", (ROW, '  let draft = $state("");', '  let draft = "";'))
f("11b", "T", "let, written by a function", (ROW, *after(SCRIPT_ROW, "  let presses = 0;\n")), (ROW, '    draft = "";\n', '    draft = "";\n    presses += 1;\n'), (ROW, P, "  <p>{note.summary}{presses}</p>\n"))
f("11a", "S", "let behind a getter", (STATE, "  let saving = $state(false);", "  let saving = false;"))
f("11a", "R", "let in the component", (RR, *after(RCHANGED, "  let presses = 0;\n")), (RR, '    setDraft("");\n', '    setDraft("");\n    presses += 1;\n'), (RR, RP, "      <p>\n        {note.summary}\n        {String(presses)}\n      </p>\n"))
# 12 a destructured piece of state
f("12a", "T", "const { count } = list", (APP, *after(SCRIPT_APP, "  const { count } = list;\n")), (APP, "{list.count}", "{count}"))
f("12b", "T", "of a $state object of its own", (APP, SCRIPT_APP, '  const search = $state({ query: "" });\n  const { query } = search;\n'), (APP, "bind:value={query}", "bind:value={search.query}"))
f("12a", "S", "const { filter } = $state({…})", (STATE, '  let filter = $state<Filter>("all");\n', '  const view = $state<{ filter: Filter }>({ filter: "all" });\n  const { filter } = view;\n'), (STATE, "      filter = next;", "      view.filter = next;"))
f("12b", "S", "value in place of a getter", (STATE, "    get saving(): boolean {\n      return saving;\n    },\n", "    saving,\n"))
f("12a", "R", "useCallback without what it reads", (RA, "{ type ReactElement, useState }", "{ type ReactElement, useCallback, useState }"), (RA, *after(RQ, "  const search = useCallback(() => {\n    list.load(query);\n  }, []);\n")), (RA, "          list.load(query);", "          search();"))
# 13 a prop read once
f("13a", "T", "$state(note.title)", (ROW, '  let draft = $state("");', "  let draft = $state(note.title);"))
f("13b", "T", "const title = note.title", (ROW, *after(SCRIPT_ROW, "  const title = note.title;\n")), (ROW, "<span>{position}. {note.title}", "<span>{position}. {title}"))
f("13c", "T", "given to a function of a .ts", (ROW, *after(IMPORT_ROW, '  import { titled } from "./notes.svelte.ts";\n')), (ROW, *after(SCRIPT_ROW, "  const row = titled(note.title);\n")), (ROW, "<span>{position}. {note.title}", "<span>{position}. {row.title}"), (STATE, *before("export function createNotes", "export function titled(title: string): { readonly title: string } {\n  return { title };\n}\n\n")))
f("13a", "R", "useState(note.title)", (RR, 'useState("");', "useState(note.title);"))
# 14 an effect that writes what it reads
f("14a", "T", "runs += 1 in $effect", (APP, *after(SCRIPT_APP, "  let runs = $state(0);\n\n  $effect(() => {\n    runs += list.count;\n  });\n")), (APP, "{list.count}", "{list.count}, {runs}"))
f("14b", "T", "by a function it calls", (APP, *after(SCRIPT_APP, "  let runs = $state(0);\n\n  function bump(): void {\n    runs += 1;\n  }\n\n  $effect(() => {\n    bump();\n  });\n")), (APP, "{list.count}", "{list.count}, {runs}"))
f("14a", "S", "runs += 1 in $effect", (STATE, *before(SRUN, "  let runs = $state(0);\n  $effect(() => {\n    runs += notes.length;\n  });\n\n")), (STATE, "      return notes.length;", "      return notes.length + runs;"))
f("14a", "R", "set in useEffect of what it depends on", (RA, "{ type ReactElement, useState }", "{ type ReactElement, useEffect, useState }"), (RA, *after(RQ, "  const [runs, setRuns] = useState(0);\n\n  useEffect(() => {\n    setRuns(runs + 1);\n  }, [runs]);\n")), (RA, "{list.count}", "{list.count}, {runs}"))
# 15 an effect that tracks a value it should not
EFF = '{0}$effect(() => {{\n{0}  const player = new Audio(note.id);\n{0}  player.volume = {1};\n{0}  void player.play();\n{0}  return () => {{\n{0}    player.pause();\n{0}  }};\n{0}}});\n'
f("15", "T", "$effect reads volume", (ROW, *after(SCRIPT_ROW, "  let volume = $state(1);\n\n" + EFF.format("  ", "volume"))), (ROW, P, '  <input type="range" aria-label="Volume" max="1" step="0.1" bind:value={volume} />\n' + P))
f("15", "S", "$effect reads volume", (STATE, *before("export function createNotes", "export function playing(note: Note): { volume: number } {\n  const sound = $state({ volume: 1 });\n" + EFF.format("  ", "sound.volume") + "  return sound;\n}\n\n")))
f("15", "R", "useEffect lists volume", (RR, "{ type ReactElement, useRef, useState }", "{ type ReactElement, useEffect, useRef, useState }"), (RR, *after(RCHANGED, "  const [volume, setVolume] = useState(1);\n" + EFF.format("  ", "volume").replace("$effect", "useEffect").replace("  });\n", "  }, [note.id, volume]);\n"))), (RR, RP, "      <button\n        type=\"button\"\n        onClick={() => {\n          setVolume(0.5);\n        }}\n      >\n        Quiet\n      </button>\n" + RP))
# 16, 17 keys
f("16", "T", "{#each} with no key", (APP, "as note, index (note.id)", "as note, index"))
f("16", "R", "map with no key", (RA, "            key={note.id}\n", ""))
f("17", "T", "the key is the index", (APP, "as note, index (note.id)", "as note, index (index)"))
f("17", "R", "the key is the index", (RA, "key={note.id}", "key={index}"))
# 18 nesting
f("18a", "T", "<div> in <p>, one file", (ROW, P, "  <p><div>{note.summary}</div></p>\n"))
f("18b", "T", "<p> round a component of <li>", (APP, "  <ul>\n", "  <p>\n"), (APP, "  </ul>\n", "  </p>\n"))
f("18a", "R", "<div> in <p>, one file", (RR, RP, "      <p>\n        <div>{note.summary}</div>\n      </p>\n"))
f("18b", "R", "<p> round a component of <li>", (RA, "      <ul>\n", "      <p>\n"), (RA, "      </ul>\n", "      </p>\n"))
# 19 html
f("19", "T", "{@html} of a server's string", (ROW, P, "  <p>{@html note.summary}</p>\n"))
f("19", "S", "innerHTML of a server's string", (STATE, *before("export function createNotes", "export function draw(target: Element, note: Note): void {\n  target.innerHTML = note.summary;\n}\n\n")))
f("19", "R", "dangerouslySetInnerHTML", (RR, RP, "      <p dangerouslySetInnerHTML={{ __html: note.summary }} />\n"))
# 20, 21
f("20", "T", "image without alt", (ROW, " alt={note.title}", ""))
f("20", "R", "image without alt", (RR, " alt={note.title}", ""))
f("21", "T", "onclik", (ROW, "onclick={save}", "onclik={save}"))
f("21", "R", "onClik", (RR, "onClick={save}", "onClik={save}"))
# 22 never taken down
L = '  onMount(() => {\n    globalThis.addEventListener("focus", () => {\n      list.load(query);\n    });\n  });\n'
f("22a", "T", "listener", (APP, *after(SCRIPT_APP, "\n" + L)))
f("22b", "T", "timer", (APP, *after(SCRIPT_APP, "\n  onMount(() => {\n    setInterval(() => {\n      list.load(query);\n    }, 1000);\n  });\n")))
f("22c", "T", "subscription", (APP, *after(SCRIPT_APP, '\n  onMount(() => {\n    const feed = new EventSource("/api/feed");\n    feed.onmessage = (): void => {\n      list.load(query);\n    };\n  });\n')))
SL = '  $effect(() => {\n    globalThis.addEventListener("focus", () => {\n      dispatch({ kind: "loaded", notes: [] });\n    });\n  });\n\n'
f("22a", "S", "listener", (STATE, *before(SRUN, SL)))
f("22b", "S", "timer", (STATE, *before(SRUN, SL.replace('globalThis.addEventListener("focus", () => {', "setInterval(() => {").replace("    });\n  });", "    }, 1000);\n  });"))))
RI = (RA, "{ type ReactElement, useState }", "{ type ReactElement, useEffect, useState }")
f("22a", "R", "listener", RI, (RA, *after(RQ, "\n" + L.replace("onMount", "useEffect").replace("    });\n  });", "    });\n  }, [list, query]);"))))
f("22b", "R", "timer", RI, (RA, *after(RQ, "\n  useEffect(() => {\n    setInterval(() => {\n      list.load(query);\n    }, 1000);\n  }, [list, query]);\n")))
# 23 class
f("23a", "T", "class in a component with a <style>", (ROW, "<span>", '<span class="heading">'))
f("23b", "T", "class in a component without one", (APP, '<h1>', '<h1 class="heading">'))
f("23a", "R", "className no stylesheet has", (RR, "<span>", '<span className="heading">'))
# 24 unused
f("24a", "T", "variable", (ROW, *after(SCRIPT_ROW, "  const spare = 1;\n")))
f("24a", "S", "variable", (STATE, *before(SRUN, "  const spare = 1;\n")))
f("24a", "R", "variable", (RR, *after(RCHANGED, "  const spare = 1;\n")))
f("24b", "T", "import", (ROW, *after(IMPORT_ROW, SAVE_IMPORT)))
f("24b", "S", "import", (REDUCE, *before("export interface Note", 'import { fetchNotes } from "./api.ts";\n\n')))
f("24b", "R", "import", (RR, *after(RNOTE, RSAVE_IMPORT)))
f("24c", "T", "css rule in <style>", (ROW, "  .done {", "  .spare {\n    color: red;\n  }\n\n  .done {"))
f("24c", "S", "css rule in app.css", ("app.css", ".failure {", ".spare {\n  color: blue;\n}\n\n.failure {"))
f("24c", "R", "css rule in app.css", ("app.css", ".failure {", ".spare {\n  color: blue;\n}\n\n.failure {"))
f("24d", "T", "prop declared, never read", (ROW, "    label?: string;\n", "    label?: string;\n    spare?: string;\n"))
f("24d", "R", "prop declared, never read", (RR, "  label?: string;\n", "  label?: string;\n  spare?: string;\n"))
# 25, 26
f("25", "T", "an older answer wins", (APP, *after(IMPORT_APP, '  import { fetchNotes } from "./api.ts";\n')), (APP, *after(SCRIPT_APP, "\n  async function search(): Promise<void> {\n    const notes = await fetchNotes(query);\n    list.dispatch({ kind: \"loaded\", notes });\n  }\n")), (APP, "      list.load(query);", "      void search();"))
f("25", "S", "an older answer wins", (STATE, "        if (turn === latest) {\n          dispatch({ kind: \"loaded\", notes: loaded });\n        }\n", "        dispatch({ kind: \"loaded\", notes: loaded });\n"), (STATE, "      latest += 1;\n      const turn = latest;\n", ""), (STATE, "  let latest = 0;\n", ""))
f("25", "R", "an older answer wins", (RS, "        if (turn === latest.current) {\n          dispatch({ kind: \"loaded\", notes: loaded });\n        }\n", "        dispatch({ kind: \"loaded\", notes: loaded });\n"), (RS, "      latest.current += 1;\n      const turn = latest.current;\n", ""), (RS, "  const latest = useRef(0);\n", ""))
f("26", "T", "a double press sends twice", (ROW, *after(IMPORT_ROW, SAVE_IMPORT)), (ROW, *after(SCRIPT_ROW, "\n  async function send(): Promise<void> {\n    await saveTitle(note.id, draft);\n  }\n")), (ROW, "    onsave(note.id, draft);\n", "    void send();\n"), (ROW, "    draft = \"\";\n", ""))
f("26", "S", "a double press sends twice", (STATE, "      if (saving) {\n        return;\n      }\n", ""))
f("26", "R", "a double press sends twice", (RS, "      if (busy.current) {\n        return;\n      }\n", ""), (RS, "    busy.current = true;\n", ""), (RS, "      busy.current = false;\n", ""), (RS, "  const busy = useRef(false);\n", ""))
