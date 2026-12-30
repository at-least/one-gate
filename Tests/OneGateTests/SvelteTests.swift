import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private let mapper = #""contentMappers": [{ "package": "@sveltejs/ts-content-mapper" }]"#

/// A tsconfig.json of components as the standard has it, with `more` beside its compilerOptions.
private func tsconfig(_ more: String = mapper, include: String = #""src""#) -> String {
  let standard = standardCompilerOptions.map { ", \"\($0.key)\": \($0.value)" }.joined()
  return """
    {
      // what runs in a browser
      "compilerOptions": {
        "module": "esnext", "moduleResolution": "bundler", "target": "es2024",
        "lib": ["es2024", "dom", "dom.iterable"], "types": ["svelte"]\(standard)
      },
      "include": [\(include)]\(more.isEmpty ? "" : ",\n  \(more)"),
    }

    """
}

/// A component with a prop of each kind, state, an event and a style, as the standard has it.
private let row = """
  <script lang="ts">
    interface Props {
      title: string;
      position: number;
      label?: string;
      image?: string | undefined;
      onsave: (title: string) => void;
    }

    let { title, position, label = "Title", image, onsave }: Props = $props();

    let draft = $state("");

    function save(): void {
      onsave(draft);
      draft = "";
    }
  </script>

  <li class="row">
    <span>{position}. {title}</span>
    {#if image !== undefined}
      <img src={image} alt={title} />
    {/if}
    <label>{label} <input bind:value={draft} /></label>
    <button type="button" onclick={save}>Save</button>
  </li>

  <style>
    .row {
      display: flex;
    }
  </style>

  """

private let list = """
  <script lang="ts">
    import Row from "./Row.svelte";

    const titles: readonly string[] = ["a", "b"];
    let saved = $state("");
  </script>

  <p>{saved}</p>
  <ul>
    {#each titles as title, index (title)}
      <Row
        {title}
        position={index + 1}
        onsave={(draft) => {
          saved = draft;
        }}
      />
    {/each}
  </ul>

  """

/// A repository of two components that meets the standard, but for its one-gate.json.
let repositoryOfSvelte = [
  ".gitignore": "node_modules/\n",
  "package.json": #"{ "type": "module", "devDependencies": { "svelte": "5.63.0" } }"# + "\n",
  "package-lock.json": lockOfSvelte,
  "tsconfig.json": tsconfig(),
  "src/Row.svelte": row,
  "src/List.svelte": list,
]

private func refusal(of files: [String: String], frozen: [String] = []) throws -> String? {
  try inRepository(files) { folder in
    do {
      let sums = try frozen.map { ($0, try sha256(of: "\(folder)/\($0)")) }
      try refuseWhatIsNotTheStandard(
        repository: folder, frozen: Dictionary(uniqueKeysWithValues: sums))
      return nil
    } catch let refused as Refused {
      return refused.description
    }
  }
}

private func refusal(with changed: [String: String], frozen: [String] = []) throws -> String? {
  try refusal(of: repositoryOfSvelte.merging(changed) { $1 }, frozen: frozen)
}

/// `text` with one edit of it, which has to be of something it holds once.
private func edited(_ text: String, _ old: String, _ new: String) throws -> String {
  try #require(text.ranges(of: old).count == 1, "\(old)")
  return text.replacingOccurrences(of: old, with: new)
}

@Test func componentsAsTheStandardHasThemPass() throws {
  let said = try refusal(with: [
    // a .ts file knows the props of the component it imports
    "src/props.ts": """
    import type { ComponentProps } from "svelte";
    import type Row from "./Row.svelte";

    export const label: ComponentProps<typeof Row>["label"] = "Name";

    """
  ])
  #expect(said == nil, "\(said ?? "")")
}

/// All of them in one refusal, each with its line, and with what mends it where the message does not say that.
@Test func eachFaultOfAComponentIsRefusedWithItsLine() throws {
  let faults: [(name: String, text: String, old: String, new: String, told: String)] = [
    (
      "LeftOut", list, "      position={index + 1}\n", "",
      ":11: Property 'position' is missing in type"
    ),
    (
      "WrongType", list, "position={index + 1}", "position={String(index + 1)}",
      ":13: Type 'string' is not assignable to type 'number'."
    ),
    (
      "MisspeltProp", list, "position={index + 1}", "position={index + 1} lable=\"Name\"",
      ":13: Object literal may only specify known properties, and '\"lable\"' does not exist"
    ),
    ("InTheScript", row, "onsave(draft);", "onsave(1);", ":15: Argument of type 'number'"),
    (
      "Undefined", row, "<span>{position}.", "<span>{image.length}.",
      ":21: 'image' is possibly 'undefined'. [TS18048]"
    ),
    (
      "PlainLet", row, "let draft = $state(\"\")", "let draft = \"\"",
      """
      :12: `draft` is updated, but is not declared with `$state(...)`. Changing its value will not correctly trigger updates [non_reactive_update]
        fix: let name = $state(…), so the markup follows it
      """
    ),
    (
      "ReadOnce", row, "let draft = $state(\"\")", "let draft = $state(title)",
      """
      :12: This reference only captures the initial value of `title`. Did you mean to reference it inside a `$derived(...)` instead? [state_referenced_locally]
        fix: read it in $derived(…), which follows it; what is read in <script> is read once
      """
    ),
    (
      "NoAlt", row, " alt={title}", "",
      ":23: `<img>` element should have an alt attribute [a11y_missing_attribute]"
    ),
    (
      "NoTitle", row, "<span>{position}.", "<iframe src=\"/a\"></iframe><span>{position}.",
      ":21: `<iframe>` element should have a title attribute [a11y_missing_attribute]"
    ),
    (
      "NoHref", row, "<span>{position}.", "<a>Next</a><span>{position}.",
      ":21: `<a>` element should have an href attribute [a11y_missing_attribute]"
    ),
    ("MisspeltEvent", row, "onclick=", "onclik=", ":26: Object literal may only specify"),
    (
      "UnusedVariable", row, "  let draft", "  const spare = 1;\n  let draft",
      ":12: 'spare' is declared but its value is never read. [TS6133]"
    ),
    (
      "UnusedSnippet", row, "<span>{position}.",
      "{#snippet spare()}<b>Next</b>{/snippet}<span>{position}.",
      ":21: 'spare' is declared but its value is never read. [TS6133]"
    ),
    (
      "UnusedImport", row, "  interface Props",
      "  import { tick } from \"svelte\";\n  interface Props",
      ":2: 'tick' is declared but its value is never read. [TS6133]"
    ),
    (
      "UnusedRule", row, "  .row {", "  .spare {\n    color: red;\n  }\n\n  .row {",
      """
      :30: Unused CSS selector ".spare" [css_unused_selector]
        fix: delete the rule, or give the class to what it is for
      """
    ),
  ]
  var files: [String: String] = [:]
  for fault in faults {
    files["src/\(fault.name).svelte"] = try edited(fault.text, fault.old, fault.new)
  }
  let refused = try #require(try refusal(with: files))
  for fault in faults {
    #expect(
      refused.contains("src/\(fault.name).svelte\(fault.told)"), "\(fault.name)\n\(refused)")
  }
  // each other message says itself what to write
  let fixes = faults.map { $0.told.ranges(of: "\n  fix: ").count }.reduce(0, +)
  #expect(refused.ranges(of: "\n  fix: ").count == fixes, "\(refused)")
  #expect(refused.contains("\ntsc and svelte-check report the above: mend the code"), "\(refused)")
  #expect(!refused.contains("src/Row.svelte"), "\(refused)")
  #expect(!refused.contains("src/List.svelte"), "\(refused)")
}

/// tsc looks at no type until each component can be read, so such a fault is told alone.
@Test func aComponentTheCompilerCannotReadIsRefusedWithItsLine() throws {
  let refused = try #require(
    try refusal(with: [
      "src/Row.svelte": try edited(
        row, "<span>{position}. {title}</span>", "<p><div>{position} {title}</div></p>")
    ]))
  #expect(
    refused
      == "src/Row.svelte:21: `</p>` attempted to close element that was already automatically closed by `<div>` (cannot nest "
      + "`<div>` inside `<p>`) [element_invalid_closing_tag_autoclosed]\ntsc and svelte-check report the above: mend the code"
  )
  let refusedOfItsSyntax = try #require(
    try refusal(with: ["src/Row.svelte": try edited(row, "{position}.", "{position")]))
  #expect(refusedOfItsSyntax.contains("src/Row.svelte:21: "), "\(refusedOfItsSyntax)")
  #expect(!refusedOfItsSyntax.contains("https:"), "\(refusedOfItsSyntax)")
}

@Test func aWrongPropOfAComponentThatAScriptMountsIsRefused() throws {
  let refused = try #require(
    try refusal(with: [
      "src/main.ts": """
      import { mount } from "svelte";
      import Row from "./Row.svelte";

      mount(Row, { target: document.body, props: { title: "a", position: "1", onsave: (): void => {} } });

      """
    ]))
  #expect(
    refused.contains(
      "src/main.ts(4,58): error TS2322: Type 'string' is not assignable to type 'number'."),
    "\(refused)")
  // tsc's finding, which svelte-check has too
  #expect(refused.ranges(of: "src/main.ts").count == 1, "\(refused)")
}

/// svelte takes the import of any name that ends in .svelte for a component of no known props.
@Test func aComponentThatIsNotThereIsRefusedWhereAScriptImportsIt() throws {
  let refused = try #require(
    try refusal(with: [
      "src/main.ts": "import Rwo from \"./Rwo.svelte\";\n\nexport const component = Rwo;\n"
    ]))
  #expect(refused.contains("src/main.ts"), "\(refused)")
  #expect(refused.contains("Cannot find module './Rwo.svelte'"), "\(refused)")
}

/// A one-gate.json, for a run of the program itself.
private func description(_ more: String = "") -> String {
  """
  {
    "systems": ["linux", "macOS"],\(more)
    "parts": [
      {
        "part": "a",
        "steps": [
          {
            "step": "b",
            "run": ["true"],
            "reads": ["package.json"],
            "fix": "mend it"
          }
        ]
      }
    ]
  }

  """
}

private let declarationOfEveryComponent = "declare module '*.svelte'"

/// The first program holds no component, so svelte-check, which takes svelte's declaration of every one out of
/// node_modules, runs after tsc has read it.
@Test func anImportOfAComponentThatIsNotThereIsRefusedAtTheFirstRun() throws {
  var files = repositoryOfSvelte.filter { !$0.key.hasPrefix("src/") }
  files["tsconfig.json"] = nil
  files["one-gate.json"] = description()
  for (folder, name, text) in [
    ("a", "a.ts", "import \"./DoesNotExist.svelte\";\n"), ("b", "Row.svelte", row),
  ] {
    files["\(folder)/tsconfig.json"] = tsconfig(include: "\"\(name)\"")
    files["\(folder)/\(name)"] = text
  }
  try inRepository(files) { folder in
    let runs = try (1...2).map { _ in try oneGate("standard", in: folder) }
    for run in runs {
      #expect(run.end != .exited(0), "\(run.log)")
      #expect(run.log.contains("a/a.ts(1,8): error TS2882: "), "\(run.log)")
    }
    let said = "took the declaration of every *.svelte out of node_modules/svelte/types/index.d.ts"
    #expect(runs.map { $0.log.contains(said) } == [true, false], "\(runs.map(\.log))")
  }
}

/// The script's own folder has a node_modules, in which no component and no tsconfig.json finds svelte.
@Test func anImportOfAComponentThatIsNotThereIsRefusedBesideASvelteOfTheScriptsOwn() throws {
  var files = repositoryOfSvelte
  files["one-gate.json"] = description()
  files["a/tsconfig.json"] = tsconfig(include: #""web""#)
  files["a/web/a.ts"] = """
    import type { Component } from "svelte";
    import Gone from "./DoesNotExist.svelte";

    export const gone: Component = Gone;

    """
  for name in ["package.json", "package-lock.json"] { files["a/web/\(name)"] = files[name] }
  try inRepository(files) { folder in
    let run = try oneGate("standard", in: folder)
    #expect(run.end != .exited(0), "\(run.log)")
    #expect(run.log.contains("Cannot find module './DoesNotExist.svelte'"), "\(run.log)")
    #expect(
      run.log.contains(
        "took the declaration of every *.svelte out of a/web/node_modules/svelte/types/index.d.ts"),
      "\(run.log)")
  }
}

/// The first run finds node_modules as npm writes it, and the second as the first left it.
@Test func whatMountsAComponentPassesOverAFreshNodeModulesAndOverOneThatARunLeft() throws {
  var files = repositoryOfSvelte.merging(["src/main.ts": main]) { $1 }
  files["one-gate.json"] = description()
  try inRepository(files) { folder in
    var runs = [try oneGate("standard", in: folder)]
    // else the pass of the first is the second's
    try OneGateFixtures.write(
      ["src/Row.svelte": try edited(row, "= \"Title\"", "= \"Words\"")], in: folder)
    runs.append(try oneGate("standard", in: folder))
    for (run, isFresh) in zip(runs, [true, false]) {
      #expect(run.end == .exited(0), "\(run.log)")
      #expect(run.log.contains("TypeScript, JavaScript and CSS took"), "\(run.log)")
      #expect(run.log.contains("took the declaration of every *.svelte") == isFresh, "\(run.log)")
      #expect(!run.log.contains("oxlint"), "\(run.log)")
    }
  }
}

@Test func aDeclarationOfEveryComponentThatCannotBeTakenOutIsRefusedWithItsFile() throws {
  try inRepository(repositoryOfSvelte) { folder in
    try refuseWhatIsNotTheStandard(repository: folder)
    let types = "node_modules/svelte/types/index.d.ts"
    let blanked = try bytes(ofFile: "\(folder)/\(types)")
    #expect(blanked.range(of: Data(declarationOfEveryComponent.utf8)) == nil)
    func refusal() -> String {
      let refused = #expect(throws: Refused.self) {
        try refuseWhatIsNotTheStandard(repository: folder)
      }
      return refused?.description ?? ""
    }
    // as svelte's own, but on one line
    try OneGateFixtures.write([types: "\(declarationOfEveryComponent) {}\n"], in: folder)
    let otherwise = refusal()
    #expect(otherwise.contains("\(types) declares every *.svelte"), "\(otherwise)")
    try OneGateFixtures.write([types: "\(declarationOfEveryComponent) {\n}\n"], in: folder)
    let holding = "\(folder)/node_modules/svelte/types"
    let held = try names(inFolder: holding)
    let files = FileManager.default
    try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: holding)
    defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: holding) }
    let closed = refusal()
    #expect(closed.contains("\(types) cannot be written: Permission denied"), "\(closed)")
    #expect(try Set(names(inFolder: holding)) == Set(held))
  }
}

/// svelte-check tells none of what tsc finds there.
@Test func aFaultOfAComponentThatSvelteCheckLeavesOutIsToldAsTscHasIt() throws {
  let refused = try #require(
    try refusal(with: [
      "src/Coffee.svelte": """
      <script lang="coffee">
        let a: number = 1;
      </script>

      <p>{a}</p>

      """
    ]))
  #expect(
    refused.hasPrefix(
      "src/Coffee.svelte(2,10): error TS8010: Type annotations can only be used in TypeScript files.\n"
    ), "\(refused)")
}

/// What svelte2tsx writes of each of these is no fault to tsc, so none of its findings is left out.
@Test func whatSvelte5HasForAComponentPasses() throws {
  let said = try refusal(with: [
    "src/Many.svelte": """
    <script module lang="ts">
      export const shared = $state({ open: false });
      export function toggle(): void {
        shared.open = !shared.open;
      }
    </script>

    <script lang="ts" generics="T extends string">
      import type { Snippet } from "svelte";
      import { flip } from "svelte/animate";
      import type { Attachment } from "svelte/attachments";
      import type { HTMLAttributes } from "svelte/elements";
      import { writable } from "svelte/store";
      import { fade } from "svelte/transition";
      import Row from "./Row.svelte";

      interface Props extends HTMLAttributes<HTMLDivElement> {
        items: readonly T[];
        value?: T | undefined;
        line: Snippet<[T]>;
      }

      let { items, value = $bindable(), line, ...rest }: Props = $props();
      const id = $props.id();
      const count = writable(0);
      let element = $state<HTMLDivElement>();
      let checked = $state<boolean>(false);
      let width = $state(0);
      let tag = $state("p");
      const Chosen = $derived(checked ? Row : undefined);
      const total = $derived.by(() => items.length + width);
      const watch: Attachment = (attached) => {
        attached.setAttribute("data-seen", "");
      };

      $effect(() => {
        element?.focus();
        $count = total;
      });

      function first(): void {
        value = items[0];
      }
    </script>

    <svelte:options runes={true} />
    <svelte:window onresize={first} />
    <svelte:document onvisibilitychange={toggle} />
    <svelte:head><title>{$count}</title></svelte:head>

    {#snippet bold(text: string)}
      <b>{text}</b>
    {/snippet}

    <svelte:boundary>
      <div
        bind:this={element}
        bind:clientWidth={width}
        {@attach watch}
        style:color="red"
        class={["a", { b: checked }]}
        {...rest}
      >
        <input type="checkbox" bind:checked {id} aria-label="Shown" />
        <input bind:value={() => tag, (next) => { tag = next; }} aria-label="Tag" />
        {#each items as item (item)}
          <i animate:flip transition:fade={{ duration: 3 }}>{@render bold(item)}{@render line(item)}</i>
        {:else}
          <p>None</p>
        {/each}
        <svelte:element this={tag}>x</svelte:element>
        {#if Chosen}
          <Chosen title="a" position={1} onsave={toggle} />
        {/if}
        {#await Promise.resolve(1) then one}{one}{:catch error}{String(error)}{/await}
        {#key value}<button type="button" onclick={first}>First</button>{/key}
      </div>
      {#snippet failed(error, reset)}
        <button type="button" onclick={reset}>{String(error)}</button>
      {/snippet}
    </svelte:boundary>

    """,
    "src/Plain.svelte": """
    <script>
      let { name, onsave } = $props();
      let draft = $state("");
      function save(event) {
        onsave(draft, event);
      }
    </script>

    <label>{name} <input bind:value={draft} /></label>
    <button type="button" onclick={save}>Save</button>

    """,
  ])
  #expect(said == nil, "\(said ?? "")")
}

/// A folder is npm's by its whole name, and a path may hold a parenthesis, as one of SvelteKit's groups does.
@Test func aFindingIsOfTheFileThatItsWholePathNames() throws {
  let faulty = try edited(row, "onsave(draft);", "onsave(1);")
  let wrong = "export const a: number = \"a\";\n"
  let refused = try #require(
    try refusal(
      with: [
        "src/fake_node_modules/App.svelte": faulty, "src/fake_node_modules/a.ts": wrong,
        "src/(app)/Row.svelte": faulty, "src/(app)/a.ts": wrong,
        "src/(app)/Old.svelte": faulty, "src/(app)/old.ts": wrong,
      ], frozen: ["src/(app)/Old.svelte", "src/(app)/old.ts"]))
  for told in [
    "src/fake_node_modules/App.svelte:15: ", "src/fake_node_modules/a.ts(1,14): ",
    "src/(app)/Row.svelte:15: ", "src/(app)/a.ts(1,14): ",
  ] {
    #expect(refused.contains("\(told)"), "\(refused)")
  }
  #expect(refused.split(separator: "\n").count == 5, "each once, and what to do\n\(refused)")
}

@Test func whatTscPrintsIsReadIntoTheFileOfEachFinding() {
  let read = findingsOfTsc(printed: [
    "src/(app)/a.ts(4,14): error TS2322: Type '(1,2): ' is wrong.", "  and why",
    "src/A.svelte(1,2): error svelte: Says why", "https://svelte.dev/e/a_rule",
    "error TS2688: Cannot find 'a'.", "  and why",
  ])
  #expect(read.map(\.file) == ["src/(app)/a.ts", "src/A.svelte", nil])
  #expect(read.map { $0.told.split(separator: "\n").count } == [2, 2, 2])
}

/// svelte-check counts the tsconfig.json that it tells such a fault of among the files.
@Test func aFaultThatIsOfNoFileOfTheProgramIsToldOnceAtTheTsconfig() throws {
  let refused = try #require(
    try refusal(with: [
      "tsconfig.json": try edited(tsconfig(), #"["svelte"]"#, #"["svelte", "not-there"]"#)
    ]))
  #expect(
    refused.hasPrefix(
      "tsconfig.json: error TS2688: Cannot find type definition file for 'not-there'.\n"),
    "\(refused)")
  #expect(refused.ranges(of: "TS2688").count == 1, "\(refused)")
  #expect(refused.contains("\ntsconfig.json: svelte-check did not run, "), "\(refused)")
  #expect(!refused.contains("one-gate-"), "a path of the run's folder\n\(refused)")
}

/// As macOS's temporary folder is one. tsc takes the folder it runs in from PWD where that names it, the link's too.
@Test func aRepositoryReachedThroughALinkIsToldAsByItsOwnPath() throws {
  let faulty = try edited(row, "onsave(draft);", "onsave(1);")
  let changed = [
    "tsconfig.json": try edited(tsconfig(), "\"target\"", "\"allowJs\": true, \"target\""),
    "src/Row.svelte": faulty, "src/Old.svelte": faulty,
    "src/a.ts": "export const a: number = \"a\";\n",
    "src/old.ts": "export const old: number = \"a\";\n",
  ]
  try inRepository(repositoryOfSvelte.merging(changed) { $1 }) { folder in
    let link = "\(folder)/../link"
    try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: folder)
    let sums = try ["src/Old.svelte", "src/old.ts"].map {
      "\"\($0)\": \"\(try sha256(of: "\(folder)/\($0)"))\""
    }
    try OneGateFixtures.write(
      ["one-gate.json": description("\n  \"frozen\": { \(sums.joined(separator: ", ")) },")],
      in: folder)
    func log() throws -> String {
      try oneGate("standard", in: link, environment: ["PWD": link]).log
    }
    let faults = try log()
    #expect(faults.contains("src/Row.svelte:15: "), "\(faults)")
    #expect(faults.ranges(of: "src/a.ts").count == 1, "\(faults)")
    #expect(!faults.contains("../"), "\(faults)")
    #expect(!faults.lowercased().contains("src/old"), "\(faults)")
    // what JavaScript imports is asked of tsc by itself, once nothing else is wrong
    try OneGateFixtures.write(
      [
        "src/Row.svelte": row, "src/a.ts": "export const a = 1;\n",
        "src/b.js": "import { b } from \"nope\";\n\nb();\n",
      ], in: folder)
    let untyped = try log()
    #expect(untyped.contains("src/b.js(1,19): error TS2307: "), "\(untyped)")
  }
}

@Test func aCommentThatTurnsACheckOffInAComponentIsRefused() throws {
  let refused = try #require(
    try refusal(with: [
      "src/Row.svelte": try edited(row, "    onsave(draft);", "    // @ts-ignore\n    onsave(1);")
    ]))
  #expect(refused.contains("src/Row.svelte:15: @ts-ignore\n"), "\(refused)")
}

@Test func componentsOfWhichNoLockNamesSvelteAreRefusedWithWhatToRun() throws {
  let without = repositoryOfSvelte.filter { !$0.key.hasPrefix("package") }
  // one of another folder is not theirs
  for files in [without, without.merging(["other/package-lock.json": lockOfSvelte]) { $1 }] {
    let refused = try #require(try refusal(of: files))
    #expect(
      refused.contains(
        "src/List.svelte\nsrc/Row.svelte\nno package-lock.json above the components above names svelte"
      ),
      "\(refused)")
    #expect(refused.contains("npm install --save-dev svelte"), "\(refused)")
  }
}

/// One that stands above no component gives none its svelte, as those of a test's own data do not.
@Test func aLockThatStandsAboveNoComponentIsNotRead() throws {
  let said = try refusal(with: ["src/testdata/package-lock.json": "no JSON\n"])
  #expect(said == nil, "\(said ?? "")")
}

@Test func aLockAboveAComponentThatIsNoJSONIsRefusedWithItsFileAndWhatToRun() throws {
  let refused = try #require(
    try refusal(with: [
      "web/A.svelte": "<p>a</p>\n", "web/package-lock.json": "no JSON\n",
    ]))
  #expect(
    refused.hasPrefix("web/package-lock.json cannot be read as a lock of npm's ("), "\(refused)")
  #expect(refused.hasSuffix("): run npm install --package-lock-only in web"), "\(refused)")
}

@Test func aTsconfigOfComponentsWithoutTheMapperIsRefusedWithTheLinesToWrite() throws {
  let refused = try #require(try refusal(with: ["tsconfig.json": tsconfig("")]))
  #expect(refused.contains("tsconfig.json: its program holds the component src/"), "\(refused)")
  #expect(refused.contains("\n  \(contentMappersOfComponents)\n"), "\(refused)")
  #expect(contentMappersOfComponents == mapper)
}

@Test func aComponentInNoProgramIsRefused() throws {
  let refused = try #require(
    try refusal(with: [
      "tsconfig.json": tsconfig(include: #""src/**/*.ts""#), "src/a.ts": "export const a = 1;\n",
    ]))
  #expect(
    refused.contains(
      "src/List.svelte\nsrc/Row.svelte\nno tsconfig.json's program holds the components above"),
    "\(refused)")
}

/// A tsconfig.json that writes neither files nor include takes what stands below its own folder.
@Test func componentsOfAFolderBelowTheRootAreReadWithNoIncludeWritten() throws {
  let include = "\"include\": [\"src\"],\n  "
  var files: [String: String] = [".gitignore": "node_modules/\n"]
  for (name, text) in repositoryOfSvelte where name != ".gitignore" { files["web/\(name)"] = text }
  files["web/tsconfig.json"] = try edited(tsconfig(), include, "")
  let said = try refusal(of: files)
  #expect(said == nil, "\(said ?? "")")
  files["web/src/Row.svelte"] = try edited(row, "onsave(draft)", "onsave(1)")
  let refused = try #require(try refusal(of: files))
  #expect(refused.contains("web/src/Row.svelte:15: Argument of type 'number'"), "\(refused)")
}

/// tsc runs what a tsconfig.json names there.
@Test func aContentMapperThatIsNotTheOneOfComponentsIsRefused() throws {
  for named in [
    #"[{ "package": "./mapper" }]"#,
    #"[{ "package": "@sveltejs/ts-content-mapper" }, { "package": "b" }]"#,
  ] {
    let refused = try #require(
      try refusal(with: ["tsconfig.json": tsconfig("\"contentMappers\": \(named)")]))
    #expect(refused.contains("tsconfig.json: contentMappers names "), "\(refused)")
    #expect(refused.contains("\n  \(contentMappersOfComponents)"), "\(refused)")
  }
}

/// tsc takes the contentMappers of one that is extended, but where the tsconfig.json has its own.
@Test func theContentMappersOfATsconfigThatIsExtendedAreAskedToo() throws {
  let other = #""contentMappers": [{ "package": "./mapper" }]"#
  func extending(_ more: String = "") -> String { "{ \"extends\": \"./base.json\"\(more) }\n" }
  #expect(try refusal(with: ["base.json": tsconfig(), "tsconfig.json": extending()]) == nil)
  #expect(
    try refusal(with: [
      "base.json": tsconfig(other), "tsconfig.json": extending(", \(mapper)"),
    ]) == nil)
  let refused = try #require(
    try refusal(with: ["base.json": tsconfig(other), "tsconfig.json": extending()]))
  #expect(
    refused.contains(
      "base.json: contentMappers names ./mapper, and tsconfig.json extends it, and tsc runs"),
    "\(refused)")
  #expect(refused.contains("\n  \(contentMappersOfComponents)"), "\(refused)")
}

/// The components beside it would else pass, though no program holds them.
@Test func anIncludeThatFindsNoFileIsRefusedAndNotTakenForNone() throws {
  let written = tsconfig(include: #""src/**/*.ts""#)
  for files in [
    ["tsconfig.json": written],
    ["base.json": written, "tsconfig.json": "{ \"extends\": \"./base\" }\n"],
  ] {
    let refused = try #require(try refusal(with: files))
    #expect(
      refused.hasPrefix(#"tsconfig.json: no file is found by its include, ["src/**/*.ts"]"#),
      "\(refused)")
    #expect(!refused.contains("one-gate-"), "a path of the run's folder\n\(refused)")
  }
}

/// tsc takes `${configDir}` for the folder of the tsconfig.json it is given, which is one of OneGate's.
@Test func whatATsconfigWritesByItsOwnFolderIsFound() throws {
  let base = try edited(
    tsconfig(include: #""${configDir}/src", "more""#), #""target""#,
    #""paths": { "$lib/*": ["${configDir}/src/lib/*", "./more/*"] }, "target""#)
  var files = [".gitignore": "node_modules/\n", "shared/base.json": base]
  for (name, text) in repositoryOfSvelte where name != ".gitignore" { files["web/\(name)"] = text }
  files.merge([
    "web/tsconfig.json": "{ \"extends\": \"../shared/base.json\" }\n",
    "web/src/lib/a.ts": "export const a: number = 1;\n",
    "shared/more/b.ts": "export const b: number = 1;\n",
    "web/src/both.ts": """
    import { a } from "$lib/a.ts";
    import { b } from "$lib/b.ts";

    export const both: string = a + b;

    """,
  ]) { $1 }
  let refused = try #require(try refusal(of: files))
  #expect(
    refused == """
      web/src/both.ts(4,14): error TS2322: Type 'number' is not assignable to type 'string'.
      tsc and svelte-check report the above: mend the code
      """)
}

@Test func whatATsconfigExtendsIsFoundByItsPathAndByItsPackage() throws {
  try inFolder { folder in
    let root = try whereItStands(folder)
    func writing(_ name: String, _ more: String = "") -> String {
      "{ // of \(name)\n \"include\": [\"\(name)\"],\(more) }"
    }
    try OneGateFixtures.write(
      [
        "base.json": writing("path"), "web/list.json": writing("list"),
        "node_modules/whole/tsconfig.json": writing("whole"),
        "node_modules/@a/part/strict.json": writing("part"),
      ], in: root)
    for (extends, include) in [
      (#""../base.json""#, "path"), (#""../base""#, "path"), (#"["../base", "./list"]"#, "list"),
      (#""\#(root)/base""#, "path"), (#""whole""#, "whole"), (#""@a/part/strict""#, "part"),
      (#""@a/part/strict.json""#, "part"),
      (#"["../base", "./tsconfig.json", "not-there"]"#, "path"),
    ] {
      try OneGateFixtures.write(["web/tsconfig.json": "{ \"extends\": \(extends) }"], in: root)
      let read = try WrittenConfiguration("web/tsconfig.json", root: root)
      #expect(read.last("include")?.value as? [String] == [include], "\(extends)")
    }
  }
}

/// Of one that a program generates, or that is frozen, no fault is told, but what a script beside it takes of it is.
@Test func aTsconfigOfComponentsThatNobodyWritesByHandIsReadWithItsMapper() throws {
  let main = """
    import type { ComponentProps } from "svelte";
    import type Row from "./Row.svelte";

    export const label: ComponentProps<typeof Row>["label"] = 1;

    """
  let files = repositoryOfSvelte.merging(["src/main.ts": main]) { $1 }
  let frozen = try #require(
    try refusal(of: files, frozen: ["src/List.svelte", "src/Row.svelte"]))
  let ignored = try #require(
    try refusal(of: files.merging([".gitignore": "node_modules/\n*.svelte\n"]) { $1 }))
  for refused in [frozen, ignored] {
    #expect(
      refused == """
        src/main.ts(4,14): error TS2322: Type 'number' is not assignable to type 'string'.
        tsc and svelte-check report the above: mend the code
        """)
  }
}

/// oxlint judges what mounts one by its type, and is given nothing of the component itself to tell.
@Test func whatMountsAComponentThatNobodyWritesByHandIsJudgedWithItsType() throws {
  let names = ["src/List.svelte", "src/Row.svelte"]
  let ofNobody = [
    "src/Row.svelte": try edited(
      try edited(row, "$state(\"\")", "$state(\"\" as string)"), "  .row {", "  .none {")
  ]
  let ignored = [".gitignore": "node_modules/\n*.svelte\n"]
  for (more, frozen) in [([:], names), (ignored, [])] {
    let files = ofNobody.merging(more) { $1 }
    let said = try refusal(with: files.merging(["src/main.ts": main]) { $1 }, frozen: frozen)
    #expect(said == nil, "\(said ?? "")")
    let notAwaited = try edited(main, "  mount(", "  fetch(\"a\");\n  mount(")
    let refused = try #require(
      try refusal(with: files.merging(["src/main.ts": notAwaited]) { $1 }, frozen: frozen))
    #expect(
      refused == """
        src/main.ts:6: Promises must be awaited, add void operator to ignore. [no-floating-promises]
          fix: await it
        oxlint reports the above
        """)
  }
}

@Test func aComponentThatNobodyWritesByHandAndTheCompilerCannotReadIsRefusedAsWhatItIs() throws {
  let files = [
    "src/main.ts": main, "src/Row.svelte": try edited(row, "{/if}", ""),
  ]
  let frozen = try refusal(with: files, frozen: ["src/List.svelte", "src/Row.svelte"])
  let ignored = try refusal(
    with: files.merging([".gitignore": "node_modules/\n*.svelte\n"]) { $1 })
  for refused in [frozen, ignored] {
    let refused = try #require(refused)
    #expect(refused.contains("\nsrc/Row.svelte:27: `</li>` attempted to close"), "\(refused)")
    #expect(
      refused.contains("\n  src/Row.svelte is frozen, generated or ignored by git"), "\(refused)")
    #expect(!refused.contains("List.svelte"), "\(refused)")
  }
}

/// Each would write a file as it runs. Nothing of a repository runs but the svelte its lock names, though both tools read
/// the components, whose faults they tell.
@Test func noConfigurationNorMapperNorCompilerOfTheRepositoryIsRun() throws {
  try inRepository(repositoryOfSvelte) { folder in
    // what the lock names is installed first, as a node_modules that is there is not replaced
    try refuseWhatIsNotTheStandard(repository: folder)
    let ran = "\(folder)/../ran"
    let append = "appendFileSync(\(String(reflecting: ran)), \"ran\\n\");\n"
    let ofRequire = "require(\"node:fs\").\(append)"
    let ofImport = "import { appendFileSync } from \"node:fs\";\n\(append)export default {};\n"
    var traps: [String: String] = [:]
    for (name, endings) in [
      ("svelte.config", ["js", "cjs", "mjs", "ts", "mts"]),
      ("vite.config", ["js", "mjs", "ts", "cjs", "mts", "cts"]),
    ] {
      for ending in endings {
        for folder in ["", "src/"] {
          traps["\(folder)\(name).\(ending)"] = ending.hasPrefix("c") ? ofRequire : ofImport
        }
      }
    }
    let mapper = "@sveltejs/ts-content-mapper"
    let packages: [(name: String, version: String, more: String)] = [
      ("vite", "8.0.0", ""),
      ("typescript", "7.1.2", #", "bin": { "tsc": "a.cjs" }"#),
      ("@typescript/native", "7.1.2", ""), ("tsrs", "7.1.2", ""),
      ("svelte-preprocess", "6.0.3", ""),
      ("prettier", "3.8.0", ""), ("prettier-plugin-svelte", "3.4.0", ""),
      (
        mapper, "0.2.2",
        #", "typescript": { "contentMapper": { "exec": ["node", "a.cjs"], "extensions": [".svelte"] } }"#
      ),
    ]
    for package in packages {
      let place = "node_modules/\(package.name)"
      // an alias of TypeScript has TypeScript's own name
      let name = package.name == "@typescript/native" ? "typescript" : package.name
      traps["\(place)/package.json"] =
        #"{ "name": "\#(name)", "version": "\#(package.version)", "main": "a.cjs"\#(package.more) }"#
      traps["\(place)/a.cjs"] = ofRequire
    }
    try OneGateFixtures.write(traps, in: folder)
    let programs = traps.keys.filter { !$0.hasSuffix(".json") }
    let loading =
      "for (const file of process.argv.slice(1)) await import(`${process.cwd()}/${file}`);"
    _ = try answer(["node", "--input-type=module", "--eval", loading] + programs, in: folder)
    #expect(said(in: ran).split(separator: "\n").count == programs.count)
    try FileManager.default.removeItem(atPath: ran)

    try OneGateFixtures.write(
      [
        "src/Faulty.svelte": try edited(row, "onsave(draft);", "onsave(1);"),
        "src/Styled.svelte": try edited(row, "<style>", "<style lang=\"scss\">"),
        "src/main.ts": """
        import type { ComponentProps } from "svelte";
        import type Row from "./Row.svelte";

        export const label: ComponentProps<typeof Row>["label"] = 1;

        """,
      ], in: folder)
    let refused = #expect(throws: Refused.self) {
      try refuseWhatIsNotTheStandard(repository: folder)
    }
    let said = refused?.description ?? ""
    #expect(said.contains("src/Faulty.svelte:15: Argument of type 'number'"), "\(said)")
    #expect(said.contains("src/main.ts(4,14): error TS2322: "), "\(said)")
    #expect(!FileManager.default.fileExists(atPath: ran))
  }
}

private let clean = """
  1767024000000 START "/r"
  1767024000100 COMPLETED 278 FILES 0 ERRORS 0 WARNINGS 0 FILES_WITH_PROBLEMS

  """
private let warned = """
  1767024000000 START "/r"
  1767024000100 {"type":"WARNING","filename":"src/A.svelte","start":{"line":3,"character":1},"end":{"line":3,"character":9},"message":"Says why\\nhttps://svelte.dev/e/a_rule","code":"a_rule","source":"svelte"}
  1767024000100 COMPLETED 278 FILES 0 ERRORS 1 WARNINGS 1 FILES_WITH_PROBLEMS

  """

@Test func whatSvelteCheckPrintsIsReadWithItsLinesFromOne() throws {
  func read(_ printed: String, _ end: End) throws -> [FindingOfSvelteCheck] {
    try findingsOfSvelteCheck(
      printed: printed, errors: "", end: end, project: "tsconfig.json", files: 278)
  }
  #expect(try read(clean, .exited(0)) == [])
  #expect(try read(warned, .exited(1)).map(\.told) == ["src/A.svelte:4: Says why [a_rule]"])
}

/// Any of them taken for a run that found nothing would pass each fault of a component.
@Test(arguments: [
  (clean, End.exited(1), 278, "0 findings read of the 0 it counts"),
  (warned, .exited(0), 278, "1 findings read of the 1 it counts"),
  (
    clean.replacingOccurrences(of: "0 ERRORS", with: "2 ERRORS"), .exited(1), 278,
    "0 findings read of the 2 it counts"
  ),
  ("", .exited(0), 278, "no line that says it read all"),
  (
    "1767024000000 FAILURE \"no svelte\"\n", .exited(1), 278,
    "a line that is not understood: FAILURE \"no svelte\""
  ),
  (clean, .exited(0), 279, "278 files read of the 279 that tsc reads"),
])
func aRunOfSvelteCheckThatDidNotReadAllIsRefused(
  printed: String, end: End, files: Int, why: String
) throws {
  let refused = #expect(throws: Refused.self) {
    try findingsOfSvelteCheck(
      printed: printed, errors: "its errors", end: end, project: "web/tsconfig.json", files: files)
  }
  let said = refused?.description ?? ""
  #expect(said.contains("its errors\nsvelte-check over web/tsconfig.json ended with"), "\(said)")
  #expect(said.contains(why), "\(said)")
}

/// svelte-check would else judge a component by another TypeScript than the scripts beside it.
@Test func svelteCheckReadsWithTheTypeScriptOfTheScripts() {
  #expect(svelteCheckPackage.contains("\"typescript\": \"\(typeScriptVersion)\""))
}

@Test func theREADMEHoldsTheContentMappersOfComponents() throws {
  let readme = try String(
    contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appending(path: "../../README.md"), encoding: .utf8)
  #expect(readme.contains("```json\n  \(contentMappersOfComponents)\n  ```"))
}

/// Shows itself below itself, as a tree does, and so imports itself.
private let tree = """
  <script lang="ts">
    import Tree from "./Tree.svelte";

    interface Node {
      name: string;
      children: readonly Node[];
    }

    let { name, children }: Node = $props();
  </script>

  <p>{name}</p>
  {#each children as child (child.name)}
    <Tree {...child} />
  {/each}

  """

/// What opens reads a state that begins as false, whose type is written.
private let opening = """
  <script lang="ts">
    let isOpen = $state<boolean>(false);

    function open(): void {
      isOpen = true;
    }
  </script>

  <button type="button" onclick={open}>Open</button>
  {#if isOpen}<p>Words</p>{/if}

  """

private let main = """
  import { mount } from "svelte";
  import List from "./List.svelte";

  const target = document.querySelector("main");
  if (target !== null) {
    mount(List, { target });
  }

  """

/// What svelte2tsx alone writes of them breaks rules of oxlint in many places. Without a component's type, oxlint refuses
/// the call of mount.
@Test func oxlintFindsNothingInComponentsAsTheStandardHasThemNorInWhatMountsThem() throws {
  let said = try refusal(with: [
    "src/main.ts": main, "src/Tree.svelte": tree, "src/Opening.svelte": opening,
  ])
  #expect(said == nil, "\(said ?? "")")
}

/// Each in the script or in the markup, by its own line, in one refusal with what is found in a .ts file.
@Test func eachFaultThatOxlintFindsInAComponentIsRefusedWithItsLine() throws {
  let faults: [(name: String, text: String, old: String, new: String, told: String)] = [
    (
      "NotAwaited", row, "    onsave(draft);", "    onsave(draft);\n    fetch(draft);",
      ":16: Promises must be awaited, add void operator to ignore. [no-floating-promises]\n  fix: await it"
    ),
    (
      "GivesAPromise", row, "onclick={save}", "onclick={save} onfocus={() => fetch(title)}",
      ":26: |[no-misused-promises]\n  fix: pass a function that returns nothing"
    ),
    (
      "IsAsync", row, "onclick={save}",
      "onclick={save}\n    onfocus={async () => {\n      await fetch(title);\n    }}",
      ":27: |[no-misused-promises]"
    ),
    (
      "AsInTheScript", row, "$state(\"\")", "$state(\"\" as string)",
      ":12: |[consistent-type-assertions]\n  fix: parse the value"
    ),
    (
      "AsInTheMarkup", row, "{position}.", "{position as number}.",
      ":21: |[consistent-type-assertions]"
    ),
    ("NotNull", row, "{position}.", "{position}{image!.length}.", ":21: |[no-non-null-assertion]"),
    ("AnyType", row, "let draft =", "let draft: any =", ":12: |[no-explicit-any]"),
    (
      "CaseLeftOut", row, "save(): void {\n    onsave(draft);",
      "save(kind: \"a\" | \"b\" | MouseEvent): void {\n    switch (kind) {\n      case \"a\":\n        onsave(draft);\n    }",
      ":15: |[switch-exhaustiveness-check]"
    ),
    (
      "ObjectInATemplate", row, "{position}.", "{`${{ position }}`}.",
      ":21: |[restrict-template-expressions]"
    ),
    (
      "UndefinedInAnAttribute", row, "class=\"row\"", "class=\"row {image}\"",
      ":20: |[restrict-template-expressions]"
    ),
    // svelte's $state gives the type of what it is given, which is false until something writes it
    (
      "NeverChanges", opening, "$state<boolean>(false)", "$state(false)",
      ":10: |[no-unnecessary-condition]\n  fix: delete the condition; where it reads a let of $state(false) that "
        + "something changes later, write the type, $state<boolean>(false)"
    ),
    // it begins at the name of the attribute, which svelte2tsx writes in quotes
    (
      "AnyInAnAttribute", row, "alt={title}", "alt={JSON.parse(title)}",
      ":23: |[no-unsafe-assignment]"
    ),
    (
      "AfterLettersOfManyBytes", row, "{position}.",
      "\(String(repeating: "é😀", count: 60))</span>\n  <span>{position as number}.",
      ":22: |[consistent-type-assertions]"
    ),
    (
      "AnyInAProp", list, "      {title}", "      title={JSON.parse(title)}",
      ":12: |[no-unsafe-assignment]"
    ),
    (
      "PropThatGivesAPromise", list,
      "onsave={(draft) => {\n        saved = draft;",
      "onsave={async () => {\n        await fetch(title);",
      ":14: |[no-misused-promises]"
    ),
    (
      "PropsOfNoType",
      "<script lang=\"ts\">\n  let { title } = $props();\n</script>\n\n<p>{title}</p>\n",
      "title }", "title }", ":2: |[no-unsafe-assignment]"
    ),
  ]
  var files = [
    "src/a.ts": "export function a(): void {\n  fetch(\"a\");\n}\n",
    "src/Egg.svelte":
      "<script lang=\"ts\">\n  import Hen from \"./Hen.svelte\";\n</script>\n\n<Hen />\n",
    "src/Hen.svelte":
      "<script lang=\"ts\">\n  import Egg from \"./Egg.svelte\";\n</script>\n\n<Egg />\n",
  ]
  for fault in faults {
    files["src/\(fault.name).svelte"] = try edited(fault.text, fault.old, fault.new)
  }
  let refused = try #require(try refusal(with: files))
  for fault in faults {
    let told = fault.told.split(separator: "|", maxSplits: 1).map(String.init)
    let found = refused.components(separatedBy: "\nsrc/").contains {
      $0.replacing(/^src\//, with: "").hasPrefix("\(fault.name).svelte\(told[0])")
        && $0.contains(told[told.count - 1])
    }
    #expect(found, "\(fault.name)\n\(refused)")
  }
  #expect(refused.contains("src/a.ts:2: Promises must be awaited"), "\(refused)")
  #expect(refused.contains("src/Egg.svelte:2: Dependency cycle detected [no-cycle]"), "\(refused)")
  #expect(refused.hasSuffix("\noxlint reports the above"), "\(refused)")
  #expect(!refused.contains(".svelte.ts"), "\(refused)")
  #expect(!refused.contains("src/Row.svelte"), "\(refused)")
  #expect(!refused.contains("src/List.svelte"), "\(refused)")
}

/// oxlint reads none of them, and says so of none where it finds a fault in another file.
@Test func aComponentOrScriptThatOxlintSkipsForItsNameIsRefused() throws {
  let faulty = "export function a(): void {\n  fetch(\"a\");\n}\n"
  for name in [
    "Row.min.svelte", "Row-min.svelte", "Row_min.svelte", "a.min.ts", "a-min.tsx", "a_min.svelte.ts",
  ] {
    let text = name.hasSuffix(".svelte") ? try edited(row, "$state(\"\")", "$state(\"\" as string)") : faulty
    let refused = try refusal(with: ["src/a.ts": faulty, "src/\(name)": text])
    #expect(
      refused?.hasPrefix("src/\(name): oxlint reads no file of such a name, as minified: ") == true,
      "\(name)\n\(refused ?? "")")
  }
}

/// JavaScript has no types to write, so a component of it is held to what a .js file is.
@Test func aComponentWhoseScriptIsJavaScriptIsHeldToTheRulesOfJavaScript() throws {
  let plain = """
    <script>
      let { title } = $props();

      function save() {
        fetch(title);
      }
    </script>

    <button type="button" onclick={save}>{title}</button>

    """
  let refused = try #require(try refusal(with: ["src/Plain.svelte": plain]))
  #expect(refused.hasPrefix("src/Plain.svelte:5: Promises must be awaited"), "\(refused)")
  #expect(refused.ranges(of: "\nsrc/").isEmpty, "\(refused)")
}

/// tsc tells a name that nothing defines in no component but one of TypeScript.
@Test func aNameThatNothingDefinesIsRefusedInEachComponent() throws {
  let typed = "<script lang=\"ts\">\n  let { title }: { title: string } = $props();\n</script>\n\n"
  for (text, line) in [
    ("<script>\n  let { title } = $props();\n  titel.trim();\n</script>\n\n<p>{title}</p>\n", 3),
    ("<script>\n  let { title } = $props();\n</script>\n\n<p>{title}{titel}</p>\n", 5),
    ("<p>Words</p>\n<p>{titel}</p>\n", 2), ("\(typed)<p>{title}{titel}</p>\n", 5),
  ] {
    let refused = try refusal(with: ["src/Plain.svelte": text])
    #expect(refused?.contains("src/Plain.svelte:\(line): ") == true, "\(refused ?? text)")
    #expect(refused?.contains("titel") == true, "\(refused ?? text)")
  }
}

/// Each name here is svelte's, the browser's or the component's own, and what svelte2tsx writes of it has more.
@Test func namesThatAreDefinedPassInComponentsOfJavaScript() throws {
  let said = try refusal(with: [
    "src/words.js": """
    import { writable } from "svelte/store";

    export const words = writable(["a", "b"]);

    """,
    "src/Plain.svelte": """
    <script module>
      let made = 0;

      export function count() {
        return made;
      }
    </script>

    <script>
      import { onMount } from "svelte";
      import { fade } from "svelte/transition";
      import Row from "./Row.svelte";
      import { words } from "./words.js";

      let { title, value = $bindable(""), children, ...rest } = $props();
      let isOpen = $state(false);
      let list = $state.raw([1, 2]);
      let field = $state();
      const id = $props.id();
      const long = $derived(title.length > 3);
      const both = $derived.by(() => `${title} ${id}`);

      $inspect(list);
      $effect(() => {
        document.title = both;
      });
      $effect.pre(() => {
        made += 1;
      });
      onMount(() => {
        field?.focus();
        $words = ["c"];
        list = [3];
      });

      function follow(node) {
        node.focus();
      }
    </script>

    <svelte:window onkeydown={(event) => (isOpen = event.key === "a")} />
    <svelte:head><title>{title}</title></svelte:head>

    {#snippet item(word, index)}
      <li>{index} {word}</li>
    {/snippet}

    <form {...rest} class:long style:color="red" use:follow>
      <input bind:value bind:this={field} />
      {#if isOpen}<p transition:fade>{list.length}</p>{/if}
      {#each $words as word, index (word)}
        {@const text = `${word}.`}
        {@render item(text, index)}
      {/each}
      {#key title}<b>{title}</b>{/key}
      {#await Promise.resolve(title)}
        <p>Words</p>
      {:then given}
        <p>{given}</p>
      {:catch error}
        <p>{error.message}</p>
      {/await}
      <Row {title} position={1} onsave={() => {}} />
      {@render children?.()}
    </form>

    """,
    "src/Words.svelte": "<p>Words</p>\n<p>{navigator.language}</p>\n",
    "src/Own.svelte": """
    <svelte:options customElement="own-words" />

    <script>
      const host = $host();
      const say = () => host.dispatchEvent(new CustomEvent("say"));
    </script>

    <button type="button" onclick={say}>Say</button>

    """,
    "src/Former.svelte": """
    <script>
      export let title;
      let count = 0;
      $: twice = count * 2;
    </script>

    <button type="button" class={$$props.class} {...$$restProps} on:click={() => (count += 1)}>
      {title} {twice}
    </button>
    {#if $$slots.more}<slot name="more" />{/if}

    """,
  ])
  #expect(said == nil, "\(said ?? "")")
}

/// Each promise is known for one only where the option that gives its type holds.
@Test func theOptionsOfEachTsconfigHoldWhereOxlintReadsItsComponents() throws {
  let sending = """
    <script lang="ts">
      import { send } from "$lib/send";

      function save(): void {
        send();
        ofTypes();
        ofInclude();
        Array.fromAsync([1]);
      }
    </script>

    <button type="button" onclick={save}>Save</button>

    """
  let options = try edited(
    try edited(
      tsconfig(include: #""src", "ambient""#), #""types": ["svelte"]"#,
      #""typeRoots": ["./types"], "types": ["given"], "paths": { "$lib/*": ["./src/lib/*"] }"#),
    #""lib": ["es2024", "#, #""lib": ["es2024", "esnext.array", "#)
  let folder = [
    "src/Sending.svelte": sending,
    "src/lib/send.ts": "export async function send(): Promise<void> {\n  await fetch(\"a\");\n}\n",
    "types/given/index.d.ts": "declare const ofTypes: () => Promise<void>;\n",
    "ambient/included.d.ts": "declare const ofInclude: () => Promise<void>;\n",
  ]
  var files = repositoryOfSvelte.merging(folder) { $1 }
  files["tsconfig.json"] = options
  for (name, text) in folder { files["web/\(name)"] = text }
  // its paths are those of the file it extends, from the folder of that one
  files["web/tsconfig.json"] =
    #"{ "extends": "../base", "include": ["src", "ambient"], \#(mapper) }"# + "\n"
  files["base.json"] = try edited(
    try edited(
      try edited(options, "./types", "./web/types"), "./src/lib/", "./web/src/lib/"),
    ",\n  \(mapper)", "")
  let refused = try #require(try refusal(of: files))
  for file in ["src/Sending.svelte", "web/src/Sending.svelte"] {
    for line in 5...8 {
      #expect(
        "\n\(refused)".contains("\n\(file):\(line): Promises must be awaited"),
        "\(file):\(line)\n\(refused)")
    }
  }
  #expect(refused.ranges(of: "]\n").count == 8, "\(refused)")
}

/// A place that a package's tsconfig.json writes is in the package, and `${configDir}` is the folder of what extends it.
@Test func thePathsOfAPackageThatIsExtendedHoldWhereOxlintReadsItsComponents() throws {
  let sending = """
    <script lang="ts">
      import { given } from "$given";
      import { send } from "$lib/send";

      function save(): void {
        send();
        given();
      }
    </script>

    <button type="button" onclick={save}>Save</button>

    """
  let ofPackage = try edited(
    tsconfig(""), #""target""#,
    #""paths": { "$lib/*": ["${configDir}/src/lib/*"], "$given": ["./given.d.ts"] }, "target""#)
  var files = repositoryOfSvelte.merging([
    "tsconfig.json": #"{ "extends": "whole", "include": ["src"], \#(mapper) }"# + "\n",
    "src/Sending.svelte": sending,
    "src/lib/send.ts": "export async function send(): Promise<void> {\n  await fetch(\"a\");\n}\n",
  ]) { $1 }
  func refused(_ package: String, in place: String) throws -> String {
    try inRepository(files) { folder in
      try installPackagesOfTheLocks(repository: folder, frozen: [])
      try OneGateFixtures.write(
        [
          "node_modules/whole/package.json": package,
          "node_modules/whole/\(place)tsconfig.json": ofPackage,
          "node_modules/whole/\(place)given.d.ts":
            "export declare const given: () => Promise<void>;\n",
        ], in: folder)
      let refused = #expect(throws: Refused.self) {
        try refuseWhatIsNotTheStandard(repository: folder, frozen: [:])
      }
      return try #require(refused).description
    }
  }
  let told = try refused(#"{ "name": "whole" }"#, in: "")
  for line in 6...7 {
    #expect(
      "\n\(told)".contains("\nsrc/Sending.svelte:\(line): Promises must be awaited"), "\(told)")
  }
  #expect(told.ranges(of: "]\n").count == 2, "\(told)")

  let elsewhere = #"{ "name": "whole", "exports": { ".": "./more/tsconfig.json" } }"#
  let ofExports = try refused(elsewhere, in: "more/")
  #expect(
    ofExports.hasPrefix("tsconfig.json has other paths by tsc than OneGate finds"), "\(ofExports)")
  files["tsconfig.json"] =
    #"{ "extends": "./node_modules/whole/more/tsconfig.json", "include": ["src"], \#(mapper) }"#
    + "\n"
  #expect(try refused(elsewhere, in: "more/") == told)
}

/// A program that holds a package.json of the repository is copied with it once.
@Test func aComponentWhoseProgramImportsAPackageJsonIsRead() throws {
  let said = try refusal(with: [
    "src/version.ts": """
    import described from "../package.json" with { type: "json" };

    export const type: string = described.type;

    """
  ])
  #expect(said == nil, "\(said ?? "")")
}

/// The package stands in a node_modules that no file of the program is beside or below, which the copy does not have.
@Test func thePathsOfAPackageBesideTheConfigurationThatExtendsItHold() throws {
  let files = repositoryOfSvelte.merging([
    "tsconfig.json": #"{ "extends": "./config/base.json", "include": ["src"], \#(mapper) }"# + "\n",
    "config/base.json": #"{ "extends": "whole" }"# + "\n",
    "src/Sending.svelte": """
    <script lang="ts">
      import { given } from "$given";

      function save(): void {
        given();
      }
    </script>

    <button type="button" onclick={save}>Save</button>

    """,
    "config/node_modules/whole/tsconfig.json": try edited(
      tsconfig(""), #""target""#, #""paths": { "$given": ["./given.d.ts"] }, "target""#),
    "config/node_modules/whole/given.d.ts": "export declare const given: () => Promise<void>;\n",
  ]) { $1 }
  let refused = try #require(try refusal(of: files))
  #expect(refused.contains("src/Sending.svelte:5: Promises must be awaited"), "\(refused)")
  #expect(refused.ranges(of: "]\n").count == 1, "\(refused)")
}

/// OneGate writes paths anew for a program with a component alone.
@Test func thePathsOfAProgramWithoutComponentsAreTscsToFind() throws {
  func refused(_ paths: String) throws -> String? {
    let ofPackage = try edited(
      tsconfig(""), #""target""#, #""paths": { "$given": ["\#(paths)"] }, "target""#)
    let files = repositoryOfSvelte.merging([
      "tools/tsconfig.json": #"{ "extends": "whole", "include": ["a.ts"] }"# + "\n",
      "tools/a.ts": "import { given } from \"$given\";\n\nexport const taken: number = given;\n",
      "tools/given.d.ts": "export declare const given: number;\n",
    ]) { $1 }
    return try inRepository(files) { folder in
      try installPackagesOfTheLocks(repository: folder, frozen: [])
      try OneGateFixtures.write(
        [
          "node_modules/whole/package.json":
            #"{ "name": "whole", "exports": { ".": "./more/tsconfig.json" } }"#,
          "node_modules/whole/more/tsconfig.json": ofPackage,
          "node_modules/whole/more/given.d.ts": "export declare const given: number;\n",
        ], in: folder)
      do {
        try refuseWhatIsNotTheStandard(repository: folder, frozen: [:])
        return nil
      } catch let refused as Refused { return refused.description }
    }
  }
  let said = try refused("./given.d.ts")
  #expect(said == nil, "\(said ?? "")")
  // a folder that tsc takes from the tsconfig.json it is given, which here is OneGate's
  let ofItsFolder = try #require(try refused("${configDir}/given.d.ts"))
  #expect(
    ofItsFolder.hasPrefix("tools/tsconfig.json has other paths by tsc than OneGate finds"),
    "\(ofItsFolder)")
}

/// Nothing else reads such a file where the repository has no component, so tsc would be given the program as one that
/// has no contentMappers.
@Test func aConfigurationThatTheSystemDoesNotGiveEndsTheRunAndIsNotTakenForOneWithoutMappers()
  throws
{
  try inRepository([
    ".gitignore": "node_modules/\n", "tsconfig.json": #"{ "extends": "./node_modules/a.json" }"#,
    "node_modules/a.json": "{ \(mapper) }\n",
  ]) { folder in
    let file = "\(folder)/node_modules/a.json"
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file)
    let error = #expect(throws: NotRead.self) {
      try withProjectsOfTsc(["tsconfig.json"], components: [], repository: folder) { _ in }
    }
    #expect(error?.path.hasSuffix("/node_modules/a.json") == true, "\(String(describing: error))")
  }
}

/// `types` names a file from the folder of the tsconfig.json, or from each of typeRoots, and else a package.
@Test func whatTypesNamesIsFoundInATsconfigOfComponents() throws {
  let sending = """
    <script lang="ts">
      function save(): void {
        ofTypes();
      }
    </script>

    <button type="button" onclick={save}>Save</button>

    """
  for (options, place) in [
    (#""types": ["./types/given.d.ts", "svelte"]"#, "types/given.d.ts"),
    (#""types": ["./types/given", "svelte"]"#, "types/given.d.ts"),
    (#""typeRoots": ["./types"], "types": ["given"]"#, "types/given/index.d.ts"),
    (#""typeRoots": ["./types"], "types": ["./given.d.ts"]"#, "types/given.d.ts"),
    (#""typeRoots": ["${configDir}/types"], "types": ["given"]"#, "types/given/index.d.ts"),
  ] {
    let refused = try #require(
      try refusal(with: [
        "tsconfig.json": try edited(tsconfig(), #""types": ["svelte"]"#, options),
        "src/Sending.svelte": sending,
        place: "declare const ofTypes: () => Promise<void>;\n",
      ]))
    #expect(
      refused == """
        src/Sending.svelte:3: Promises must be awaited, add void operator to ignore. [no-floating-promises]
          fix: await it
        oxlint reports the above
        """, "\(options)")
  }
}

/// tsc by hand finds none of these either: a package beside typeRoots, or a file by `${configDir}`.
@Test func whatTypesNamesAndTscDoesNotFindIsRefusedByTheNameThatIsWritten() throws {
  for (options, name) in [
    (#""typeRoots": ["./types"], "types": ["given", "svelte"]"#, "svelte"),
    (#""types": ["${configDir}/types/given.d.ts", "svelte"]"#, "${configDir}/types/given.d.ts"),
  ] {
    let refused = try #require(
      try refusal(with: [
        "tsconfig.json": try edited(tsconfig(), #""types": ["svelte"]"#, options),
        "types/given/index.d.ts": "declare const ofTypes: () => Promise<void>;\n",
      ]))
    #expect(refused.contains("Cannot find type definition file for '\(name)'"), "\(refused)")
    #expect(refused.ranges(of: "TS2688").count == 1, "\(refused)")
  }
}

/// `./List.svelte` is found beside the component as nodenext finds a file too.
@Test func componentsOfAProgramThatNodeResolvesAreRead() throws {
  let nodenext = try edited(
    tsconfig(), #""module": "esnext", "moduleResolution": "bundler""#, #""module": "nodenext""#)
  let said = try refusal(with: ["tsconfig.json": nodenext, "src/main.ts": main])
  #expect(said == nil, "\(said ?? "")")
}

/// The TypeScript made of List.svelte would stand where the module does.
@Test func aModuleThatHasTheNameOfAComponentIsRefusedWithWhatToRename() throws {
  let refused = try #require(
    try refusal(with: ["src/List.svelte.ts": "export const titles: readonly string[] = [];\n"]))
  #expect(refused.contains("src/List.svelte.ts: beside src/List.svelte\n"), "\(refused)")
  #expect(refused.contains("rename the module"), "\(refused)")
  // which macOS's disk takes for one name
  let other = #expect(throws: Refused.self) {
    try refuseAModuleNamedAsAComponent(["src/List.svelte"], among: ["src/list.svelte.js"])
  }
  #expect(other?.description.contains("src/list.svelte.js: beside src/List.svelte") == true)
}

@Test func elementsOfSvelteWithoutTheLineThatIsReplacedAreRefusedWithTheVersion() throws {
  try inRepository(repositoryOfSvelte) { folder in
    try refuseWhatIsNotTheStandard(repository: folder)
    let elements = URL(fileURLWithPath: "\(folder)/node_modules/svelte/elements.d.ts")
    let text = try String(contentsOf: elements, encoding: .utf8)
    try Data(try edited(text, "\n) => any;\n", "\n) => unknown;\n").utf8).write(to: elements)
    let refused = #expect(throws: Refused.self) {
      try refuseWhatIsNotTheStandard(repository: folder)
    }
    let said = refused?.description ?? ""
    #expect(
      said.contains("elements.d.ts of svelte 5.63.0 does not hold the line `) => any;` once"),
      "\(said)")
  }
}

/// A finding of oxlint in a component shows that the components were made TypeScript with the traps in place.
@Test func theTranslationRunsNoConfigurationNorPreprocessorAndWritesNothingInTheRepository() throws
{
  var files = repositoryOfSvelte
  // not written by hand, so no rule is asked of them
  files[".gitignore"] = "node_modules/\n*.config.*\n"
  files["src/Row.svelte"] = try edited(row, "{position}.", "{position as number}.")
  try inRepository(files) { folder in
    func refusal() -> String {
      let refused = #expect(throws: Refused.self) {
        try refuseWhatIsNotTheStandard(repository: folder)
      }
      return refused?.description ?? ""
    }
    let before = refusal()
    #expect(before.hasSuffix("\noxlint reports the above"), "\(before)")
    let ran = "\(folder)/../ran"
    let trap =
      "import { appendFileSync } from \"node:fs\";\nappendFileSync(\(String(reflecting: ran)), import.meta.url);\nexport default {};\n"
    var traps: [String: String] = [:]
    for place in ["", "src/"] {
      for name in ["svelte.config", "vite.config"] {
        for ending in ["js", "mjs"] { traps["\(place)\(name).\(ending)"] = trap }
      }
    }
    for package in ["svelte-preprocess", "svelte2tsx", "@sveltejs/vite-plugin-svelte"] {
      traps["node_modules/\(package)/package.json"] =
        #"{ "name": "\#(package)", "version": "1.0.0", "type": "module", "main": "a.js" }"#
      traps["node_modules/\(package)/a.js"] = trap
    }
    try write(traps, in: folder)
    let there = try FileManager.default.subpathsOfDirectory(atPath: folder).sorted()
    #expect(refusal() == before)
    #expect(!FileManager.default.fileExists(atPath: ran))
    #expect(try FileManager.default.subpathsOfDirectory(atPath: folder).sorted() == there)
  }
}

private let made =
  #"{"component":"/r/A.svelte","spans":[[0,5,3,5,0]],"typedProps":[],"isJavaScript":false}"#

/// Any of them taken for a whole one would pass what stands in a component.
@Test(arguments: [
  (made, End.exited(1), "told of 1 of the 1 components it was given; left out: none"),
  ("", .exited(0), "told of 0 of the 1 components it was given; left out: A.svelte"),
  (
    "\(made)\n\(made.replacingOccurrences(of: "A.", with: "B."))", .exited(0),
    "told of 2 of the 1 components"
  ),
  ("Debugger attached.\n\(made)", .exited(0), "a line that is not understood: Debugger attached."),
  (#"{"component":"/r/A.svelte"}"#, .exited(0), "a line that is not understood: "),
  (
    #"{"component":"/r/A.svelte","failure":"7: Unexpected token"}"#, .exited(0),
    "could not read\nA.svelte:7: Unexpected token"
  ),
  (
    made.replacingOccurrences(of: "[0,5,3,5,0]", with: "[0,5,4,5,0]"), .exited(0),
    "A.svelte: its map gives other text than it has at 4"
  ),
  (
    made.replacingOccurrences(of: "[0,5,3,5,0]", with: "[0,5,900,5,0]"), .exited(0),
    "A.svelte: its map gives other text than it has at 900"
  ),
  (
    made.replacingOccurrences(of: "[0,5,3,5,0]", with: "[0,5]"), .exited(0),
    "A.svelte: [0, 5] is no place of its map"
  ),
])
func aTranslationThatDidNotReadAllIsRefused(printed: String, end: End, why: String) throws {
  try inFolder { folder in
    try write(["A.svelte": "<p>Words</p>\n", "made/A.svelte.ts": "Words;\n"], in: folder)
    let refused = #expect(throws: Refused.self) {
      try componentsAsTypeScript(
        printed: printed.replacingOccurrences(of: "/r/", with: "\(folder)/"), errors: "its errors",
        end: end, of: [("A.svelte", "\(folder)/made/A.svelte.ts")],
        writtenByHand: ["A.svelte"], root: folder)
    }
    let said = refused?.description ?? ""
    #expect(said.contains("its errors\nsvelte2tsx ended with"), "\(said)")
    #expect(said.contains(why), "\(said)")
  }
}

/// A finding is dropped where no one wrote what it is of, and never where its place is not known.
@Test func aFindingOfOxlintIsToldDroppedOrRefusedByItsPlace() throws {
  func found(_ file: String, _ span: (Int, Int)?, code: String? = "eslint(curly)") throws
    -> [String]
  {
    try inFolder { folder in
      try write(["A.svelte": "<p>\nWords</p>\n", "made/A.svelte.ts": "Words;\n"], in: folder)
      let printed = made.replacingOccurrences(of: "[0,5,3,5,0]", with: "[0,5,4,5,0]")
      let components = try componentsAsTypeScript(
        printed: printed.replacingOccurrences(of: "/r/", with: "\(folder)/"), errors: "",
        end: .exited(0), of: [("A.svelte", "\(folder)/made/A.svelte.ts")],
        writtenByHand: ["A.svelte"], root: folder)
      let labels = span.map {
        [DiagnosticOfOxlint.Label(span: .init(offset: $0.0, length: $0.1, line: 1))]
      }
      return try findings(
        [DiagnosticOfOxlint(message: "m", code: code, help: nil, filename: file, labels: labels)],
        inWhatWasMadeOf: ["A.svelte.ts": components[0]])
    }
  }
  #expect(try found("A.svelte.ts", (0, 5)) == ["A.svelte:2: m [curly]"])
  // it ends in what svelte2tsx wrote
  #expect(try found("A.svelte.ts", (0, 7)) == ["A.svelte:2: m [curly]"])
  #expect(try found("A.svelte.ts", (5, 1)) == [])
  #expect(try found("A.svelte.ts", nil) == ["A.svelte:0: m [curly]"])
  // what oxlint cannot parse
  #expect(try found("A.svelte.ts", (5, 1), code: nil) == ["A.svelte:0: m [parse]"])
  let elsewhere = #expect(throws: Refused.self) { try found("B.svelte.ts", (0, 5)) }
  #expect(elsewhere?.description.contains("of a file that it was not given") == true)
  let beyond = #expect(throws: Refused.self) { try found("A.svelte.ts", (90, 5)) }
  #expect(beyond?.description.contains("cannot be brought back") == true)
}

/// Else a rule taken from components would be one that oxlint has under another name.
@Test func componentsAreHeldToEachRuleButThoseNamed() throws {
  func rules(_ configuration: String) throws -> [String: Data] {
    let read = try JSONSerialization.jsonObject(with: Data(configuration.utf8)) as? [String: Any]
    return try #require(read?["rules"] as? [String: Any]).mapValues {
      try JSONSerialization.data(withJSONObject: [$0], options: .sortedKeys)
    }
  }
  let all = try rules(oxlintConfiguration)
  let held = try rules(try oxlintConfigurationOfComponents(areJavaScript: false))
  #expect(
    Set(all.keys.filter { all[$0] != held[$0] })
      == ["no-loop-func", "no-unused-expressions", "prefer-const"])
}

@Test func theREADMENamesEachRuleThatNoComponentIsHeldTo() throws {
  let readme = try String(
    contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appending(path: "../../README.md"), encoding: .utf8)
  let named = oxlintRulesOffInComponents.keys.sorted().map { "`\($0)`" }
  #expect(
    readme.contains(
      "the rules \(named.dropLast().joined(separator: ", ")) and \(named.last ?? ""),"))
}
