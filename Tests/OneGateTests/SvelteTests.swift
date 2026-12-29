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
      { "part": "a", "steps": [{ "step": "b", "run": ["true"], "reads": ["package.json"], "fix": "mend it" }] }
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
      let checked = $state(false);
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
        <input bind:value={() => tag, (next) => (tag = next)} aria-label="Tag" />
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
