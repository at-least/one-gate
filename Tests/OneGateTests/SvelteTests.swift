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

private let project = [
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
  try refusal(of: project.merging(changed) { $1 })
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
  let without = project.filter { !$0.key.hasPrefix("package") }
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
  for (name, text) in project where name != ".gitignore" { files["web/\(name)"] = text }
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

/// Each would write a file as it runs. Nothing of a repository runs but the svelte its lock names.
@Test func noConfigurationNorMapperNorCompilerOfTheRepositoryIsRun() throws {
  try inRepository(project) { folder in
    let ran = "\(folder)/../ran"
    let trap =
      "require(\"node:fs\").appendFileSync(\(String(reflecting: ran)), __filename + \"\\n\");\n"
    let trapOfAModule =
      "import { appendFileSync } from \"node:fs\";\nappendFileSync(\(String(reflecting: ran)), import.meta.url);\nexport default {};\n"
    // what the lock names is installed first, as a node_modules that is there is not replaced
    try refuseWhatIsNotTheStandard(repository: folder)
    let mapper = "node_modules/@sveltejs/ts-content-mapper"
    try write(
      [
        "svelte.config.js": trapOfAModule, "src/svelte.config.js": trapOfAModule,
        "vite.config.js": trapOfAModule,
        "node_modules/vite/package.json":
          #"{ "name": "vite", "version": "8.0.0", "main": "a.js" }"#,
        "node_modules/vite/a.js": trap,
        "node_modules/typescript/package.json":
          #"{ "name": "typescript", "version": "7.1.2", "main": "a.js", "bin": { "tsc": "a.js" } }"#,
        "node_modules/typescript/a.js": trap,
        "\(mapper)/package.json":
          #"{ "name": "@sveltejs/ts-content-mapper", "version": "0.2.2", "typescript": { "contentMapper": { "exec": ["node", "a.js"], "extensions": [".svelte"] } } }"#,
        "\(mapper)/a.js": trap,
      ], in: folder)
    do { try refuseWhatIsNotTheStandard(repository: folder) } catch let refused as Refused {
      // of the traps' own layout and rules
      #expect(!refused.description.contains("svelte-check"), "\(refused)")
      #expect(!refused.description.contains("contentMappers"), "\(refused)")
    }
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
    "src/main.ts": main, "src/Tree.svelte": tree,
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
  var files = project.merging(folder) { $1 }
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
  try inRepository(project) { folder in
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
  var files = project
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
        end: end, of: [("A.svelte", "\(folder)/made/A.svelte.ts")], root: folder)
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
        end: .exited(0), of: [("A.svelte", "\(folder)/made/A.svelte.ts")], root: folder)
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
