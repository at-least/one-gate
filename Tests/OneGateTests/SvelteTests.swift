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

private func refusal(of files: [String: String]) throws -> String? {
  try inRepository(files) { folder in
    do {
      try refuseWhatIsNotTheStandard(repository: folder)
      return nil
    } catch let refused as Refused {
      return refused.description
    }
  }
}

private func refusal(with changed: [String: String]) throws -> String? {
  try refusal(of: repositoryOfSvelte.merging(changed) { $1 })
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
      ":12: This reference only captures the initial value of `title`."
    ),
    (
      "NoAlt", row, " alt={title}", "",
      """
      :23: `<img>` element should have an alt attribute [a11y_missing_attribute]
        fix: write what the image shows, or alt="" where it only decorates
      """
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
      ":30: Unused CSS selector \".spare\" [css_unused_selector]"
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
