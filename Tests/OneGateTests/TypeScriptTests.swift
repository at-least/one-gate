import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// A tsconfig.json with the standard's options but those named, and what is given beside them.
private func tsconfig(without left: String = "", and more: String = "") -> String {
  let standard = standardCompilerOptions.filter { $0.key != left }
    .map { ", \"\($0.key)\": \($0.value)" }.joined()
  return
    "{ \"compilerOptions\": { \"module\": \"nodenext\", \"target\": \"es2024\", \"types\": []\(standard)\(more) } }\n"
}

private let project = [
  "tsconfig.json": tsconfig(),
  "package.json": #"{ "type": "module" }"# + "\n",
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

@Test func typeScriptAndCSSAsTheStandardHasThemPass() throws {
  let files = project.merging([
    "src/a.ts": """
    export const sides = ["left", "right"] as const;

    export function first(words: string[]): string {
      return words[0] ?? "none";
    }

    """,
    "src/tool.config.ts": "export default { workers: 1 };\n",
    "page.js": "document.title = \"a\";\n",
    "site.css": """
    @import "tailwindcss";

    @theme {
      --gap: 1px;
    }

    @utility row {
      @apply flex;
    }

    @media (prefers-reduced-motion: reduce) {
      * {
        transition-duration: 0s !important;
      }
    }

    """,
  ]) { $1 }
  let said = try refusal(of: files)
  #expect(said == nil)
}

/// Each plant is one fault in a file otherwise as the standard has it, with the rule that names it.
@Test(arguments: [
  (
    "export function f(x: any): string {\n  return String(x);\n}\n",
    "a.ts:1: Unexpected `any`. Specify a different type. [no-explicit-any]\n  fix: write its type, or unknown and narrow it"
  ),
  ("const u: unknown = 1;\nexport const a = u as string;\n", "consistent-type-assertions"),
  (
    "export function f(x: string | null): number {\n  return x!.length;\n}\n",
    "no-non-null-assertion"
  ),
  (
    "export default function f(): void {}\n",
    "[no-default-export]\n  fix: export it by its name; only a tool's *.config.ts has a default export"
  ),
  // the rules that read types: silent were tsgolint not run
  (
    "async function f(): Promise<void> {\n  await Promise.resolve();\n}\n\nexport function g(): void {\n  f();\n}\n",
    "[no-floating-promises]\n  fix: await it"
  ),
  (
    "export function f(x: string): boolean {\n  return x !== undefined;\n}\n",
    "[no-unnecessary-condition]"
  ),
  // what is implicit is written out
  (
    "export function f(x?: string): number {\n  return x ? 1 : 2;\n}\n",
    "[strict-boolean-expressions]"
  ),
  (
    "export function f(x: \"a\" | \"b\"): number {\n  switch (x) {\n    case \"a\":\n      return 1;\n  }\n  return 2;\n}\n",
    "[switch-exhaustiveness-check]\n  fix: write a case for each one named"
  ),
  ("export function f(x: string) {\n  return x;\n}\n", "[explicit-function-return-type]"),
])
func aFaultOxlintNamesIsRefused(source: String, rule: String) throws {
  let refused = try #require(try refusal(of: project.merging(["src/a.ts": source]) { $1 }))
  #expect(refused.hasPrefix("src/a.ts:"), "\(refused)")
  #expect(refused.contains(rule), "\(refused)")
  #expect(refused.hasSuffix("\noxlint reports the above"))
}

/// The options are in the file, so tsc run by hand says what the gate does; the refusal holds the lines to write.
@Test func aTsconfigWithoutTheStandardsOptionsIsRefusedWithTheLinesToWrite() throws {
  let refused = try #require(
    try refusal(
      of: project.merging([
        "a.ts": "export const a = 1;\n",
        "tsconfig.json": tsconfig(
          without: "noUncheckedIndexedAccess",
          and: ", \"strictNullChecks\": false, \"noCheck\": true"),
      ]) { $1 }))
  #expect(
    refused.hasPrefix(
      """
      tsconfig.json: lacks "noUncheckedIndexedAccess": true
      tsconfig.json: writes "noCheck": true, which takes a check away: delete it
      tsconfig.json: writes "strictNullChecks": false, which takes a check away: delete it
      every tsconfig.json writes these compilerOptions beside its own (module, target, lib, types):
          "strict": true,
          "noUncheckedIndexedAccess": true,

      """), "\(refused)")
}

@Test func whatTscReportsIsRefused() throws {
  let said = try refusal(
    of: project.merging([
      "a.ts": "export function f(x: string[]): string {\n  return x[0];\n}\n"
    ]) { $1 })
  #expect(
    said
      == """
      a.ts(2,3): error TS2322: Type 'string | undefined' is not assignable to type 'string'.
        Type 'undefined' is not assignable to type 'string'.
      tsc reports the above: mend the code
      """)
}

/// tsc reads what tsconfig.json includes, whatever the standard leaves.
@Test func tscPrintsNoSecretAndAsksNothingOfAFrozenFile() throws {
  let wrong = "export const key: number = \"PLANTED\";\n"
  let shown = try refusal(
    of: project.merging([
      ".gitattributes": "secrets/** filter=git-crypt-me\n", "secrets/key.ts": wrong,
      "a.ts": "export const a = 1;\n",
    ]) { $1 })
  // the refusal is shown whole, as one that names a fetch which failed is another failure than one that names no secret
  #expect(
    shown?.contains("secrets/key.ts\ntsconfig.json's program holds the secrets above") == true,
    "\(shown ?? "no refusal")")
  #expect(shown?.contains("PLANTED") == false, "\(shown ?? "no refusal")")

  try inRepository(
    project.merging(["migrations/1.ts": wrong, "a.ts": "export const a = 1;\n"]) { $1 }
  ) { folder in
    let sum = try sha256(of: "\(folder)/migrations/1.ts")
    try refuseWhatIsNotTheStandard(
      repository: folder, frozen: ["migrations/1.ts": String(sum)])
  }
}

@Test func typeScriptInNoTsconfigsProgramIsRefused() throws {
  let said = try refusal(of: [
    "e2e/tsconfig.json":
      tsconfig(),
    "e2e/a.ts": "export const a = 1;\n", "scripts/b.ts": "export const b = 1;\n",
    "package.json": #"{ "type": "module" }"# + "\n",
  ])
  #expect(
    said
      == "scripts/b.ts\nno tsconfig.json's program holds the TypeScript above, so nothing checks its types: include it "
      + "in one")
}

/// Each is dropped by a browser with no word.
@Test(arguments: [
  (".a {\n  colr: red;\n}\n", "property-no-unknown"),
  (".a {\n  display: flexx;\n}\n", "declaration-property-value-no-unknown"),
  (".a {\n  color: var(--gpa);\n}\n", "no-unknown-custom-properties"),
  (".a {\n  animation: spinn 1s;\n}\n", "no-unknown-animations"),
  (".a {\n  margin: --gap;\n}\n", "Unknown value \"--gap\""),
  ("@aply print {\n  .a {\n    color: red;\n  }\n}\n", "at-rule-no-unknown"),
])
func aFaultInCSSIsRefused(source: String, rule: String) throws {
  let refused = try #require(try refusal(of: ["web/site.css": source]))
  #expect(refused.hasPrefix("web/site.css:"), "\(refused)")
  #expect(refused.contains(rule), "\(refused)")
  #expect(refused.contains("Stylelint ended with exit status"), "\(refused)")
}

@Test func aCustomPropertyAnotherStylesheetDefinesIsTaken() throws {
  let files = [
    ".gitignore": "node_modules/\nbuilt/\n",
    "tokens.css": ":root {\n  --gap: 1px;\n}\n",
    "web/site.css": """
    @import "kit";
    @import "../built/more.css";

    .a {
      margin: var(--gap);
      padding: var(--kit-gap);
      top: var(--built);
    }

    """,
  ]
  try inRepository(files) { folder in
    #expect(throws: Refused.self) { try refuseWhatIsNotTheStandard(repository: folder) }
    try write(
      [
        "node_modules/kit/index.css": ":root {\n  --kit-gap: 1px;\n}\n",
        "built/more.css": ":root {\n  --built: 1px;\n}\n",
      ], in: folder)
    try refuseWhatIsNotTheStandard(repository: folder)
  }
}

/// Stylelint ends with an error of its own on a folder it is given for a stylesheet. An `@import` names a package, a folder
/// of whose name may stand beside the file.
@Test func aFolderNamedAsAnImportIsNoStylesheet() throws {
  try inFolder { folder in
    try write(
      [
        "site.css": "@import \"kit\";\n", "kit/notes.txt": "",
        "node_modules/kit/index.css": "@import \"./more.css\";\n", "node_modules/kit/more.css": "",
      ], in: folder)
    // a comment in Latin-1, which hides no import
    try (Data([0x2F, 0x2A, 0xE9, 0x2A, 0x2F]) + Data("@import \"kit\";\n".utf8)).write(
      to: URL(fileURLWithPath: "\(folder)/site.css"))
    #expect(
      try importedStylesheets(from: ["\(folder)/site.css", "\(folder)/gone.css"])
        == ["node_modules/kit/index.css", "node_modules/kit/more.css", "site.css"].map {
          "\(folder)/\($0)"
        })
  }
}

/// Left out, each custom property that it defines would be refused as one that no stylesheet does.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a file whatever its rights, so none is refused: run this test as another user"),
  arguments: ["node_modules/kit", "node_modules/kit/index.css"])
func anImportedStylesheetThatIsNotReadIsRefusedByItsName(closed: String) throws {
  try inFolder { folder in
    try write(
      ["site.css": "@import \"kit\";\n", "node_modules/kit/index.css": ""], in: folder)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0], ofItemAtPath: "\(folder)/\(closed)")
    defer {
      try? FileManager.default.setAttributes(
        [.posixPermissions: 0o700], ofItemAtPath: "\(folder)/\(closed)")
    }
    let refused = #expect(throws: NotRead.self) {
      try importedStylesheets(from: ["\(folder)/site.css"])
    }
    #expect(refused?.path == "\(folder)/node_modules/kit/index.css")
  }
}

/// Taken for one that is not there, it would have each package told as one that npm did not install, or that no lock names.
@Test(arguments: ["package-lock.json", "node_modules/.package-lock.json"])
func aLockOfNpmsThatIsNotReadIsRefusedByItsPath(file: String) throws {
  try inFolder { folder in
    let lock = #"{"packages": {"node_modules/kit": {"version": "1.0.0"}}}"#
    let locks = ["package-lock.json": lock, "node_modules/.package-lock.json": lock]
    try write(locks, in: folder)
    #expect(try packagesOffTheLock(in: "", repository: folder) == [])
    try FileManager.default.removeItem(atPath: "\(folder)/\(file)")
    // a folder is no file to be read
    try write(["\(file)/a": ""], in: folder)
    let refused = #expect(throws: NotRead.self) {
      try packagesOffTheLock(in: "", repository: folder)
    }
    #expect(refused?.path == "\(folder)/\(file)")
  }
}

@Test func gateFormatLaysOutTypeScriptAndCSSAndSortsTheirImports() throws {
  try inRepository(
    project.merging([
      "a.ts": "import { z } from './z.ts'\nimport { b } from './b.ts'\nexport const a = b+z\n",
      "b.ts": "export const b = 1;\n", "z.ts": "export const z = 1;\n",
      "site.css": ".a{color:red}\n",
    ]) { $1 }
  ) { folder in
    #expect {
      try refuseWhatIsNotTheStandard(repository: folder)
    } throws: {
      "\($0)".contains("a.ts:0: not laid out as Biome does [format]")
        && "\($0)".contains("[assist/source/organizeImports]")
        && "\($0)".contains("site.css:0: not laid out as Biome does [format]")
    }
    #expect(try rewriteToTheStandard(repository: folder) == ["a.ts", "site.css"])
    #expect(
      try String(contentsOfFile: "\(folder)/a.ts", encoding: .utf8)
        == "import { b } from \"./b.ts\";\nimport { z } from \"./z.ts\";\nexport const a = b + z;\n"
    )
    #expect(
      try gitAnswer(["diff", "--name-only"], in: folder).split(separator: "\n") == [
        "a.ts", "site.css",
      ], "Biome's configuration is written to no file of the repository's")
    #expect(
      try gitAnswer(["ls-files", "--others"], in: folder).isEmpty,
      "Biome's configuration is written to no file of the repository's")
    try refuseWhatIsNotTheStandard(repository: folder)
    #expect(try rewriteToTheStandard(repository: folder) == [])
  }
}

@Test func aCommentThatTurnsACheckOffIsNamedAndOneThatSpeaksOfItIsNot() {
  #expect(
    exceptions(
      in: """
        // @ts-expect-error the library's type is wrong
        /* eslint-disable */
        // oxlint-disable-next-line no-debugger
        /* biome-ignore lint/suspicious/noExplicitAny: because */
        /**
         * @ts-nocheck
         */
        const a = 1; // @ts-ignore
        // no @ts-ignore is written here
        /*
          eslint-disable no-debugger */
        /* a word first
           @ts-ignore */
        // ast-grep-ignore
        const url = "https://example.com/biome-ignore";
        """) == [
        "1: @ts-expect-error", "2: eslint-disable", "3: oxlint-disable-next-line",
        "4: biome-ignore", "6: @ts-nocheck", "8: @ts-ignore", "11: eslint-disable",
        "13: @ts-ignore",
        "14: ast-grep-ignore",
      ])
}

@Test func anExceptionWrittenInAFileIsRefused() throws {
  let said = try refusal(of: ["site.css": "/* biome-ignore lint: x */\n.a {\n  color: red;\n}\n"])
  #expect(
    said
      == "site.css:1: biome-ignore\nthe standard takes no exception written in a file: delete each comment above and "
      + "mend what tsc, oxlint or Stylelint then reports; a rule that fights the design is OneGate's configuration to "
      + "change, and a test that tsc refuses a line is written in a file named *.refused.ts")
}

@Test func whatTscIsToRefuseIsWrittenInAFileOfItsOwnThatNoneImports() throws {
  let refused = """
    import { double } from "./a.ts";

    // @ts-expect-error: a text is no number
    double("1");

    """
  let files = project.merging([
    "a.ts": "export function double(x: number): number {\n  return 2 * x;\n}\n",
    "a.refused.ts": refused,
  ]) { $1 }
  let said = try refusal(of: files)
  #expect(said == nil)

  let compiles = files.merging([
    "a.refused.ts": refused.replacingOccurrences(of: "\"1\"", with: "1")
  ]) { $1 }
  let saidOfOneThatCompiles = try refusal(of: compiles)
  #expect(
    saidOfOneThatCompiles?.hasPrefix(
      "a.refused.ts(3,1): error TS2578: Unused '@ts-expect-error' directive.") == true,
    "\(saidOfOneThatCompiles ?? "taken")")

  let ignored = files.merging([
    "a.refused.ts": refused + "// @ts-ignore\ndouble(\"2\");\n"
  ]) { $1 }
  let saidOfAnIgnoredOne = try refusal(of: ignored)
  #expect(
    saidOfAnIgnoredOne?.hasPrefix("a.refused.ts:5: @ts-ignore\n") == true,
    "\(saidOfAnIgnoredOne ?? "taken")")

  let none = files.merging(["a.refused.ts": "export const b = 1;\n"]) { $1 }
  let saidOfNone = try refusal(of: none)
  #expect(saidOfNone?.contains("and this one holds none") == true, "\(saidOfNone ?? "taken")")

  let imported = files.merging(["b.ts": "import \"./a.refused.ts\";\n"]) { $1 }
  let saidOfTheImport = try refusal(of: imported)
  #expect(
    saidOfTheImport
      == "b.ts:1: ./a.refused.ts\na .refused.ts file holds only what tsc is to refuse, which oxlint does not read, so "
      + "no other file names one: move what is used to another file")
}

@Test func whatAToolWroteIsNotCheckedAsWrittenByHand() throws {
  try inRepository([
    "public/htmx.min.js": "var htmx=function(){}\n", "public/a.min.css": ".a{color:red}\n",
    "public/tailwind.css": "/*! tailwindcss v4.3.3 | MIT License */\n.a{color:red}\n",
    "public/tokens.css": "/* Code generated by tokens. DO NOT EDIT. */\n.a{color:red}\n",
    "site.css": ".a {\n  color: red;\n}\n",
  ]) { folder in
    #expect(
      try filesWrittenByHand(endingIn: [".js", ".css"], repository: folder, frozen: []) == [
        "site.css"
      ])
    try refuseWhatIsNotTheStandard(repository: folder)
  }
}

@Test func anotherToolsConfigurationOfTypeScriptOrCSSIsRefused() throws {
  for name in ["biome.json", "web/eslint.config.js", ".prettierrc.json", ".stylelintrc"] {
    let refused = try #require(try refusal(of: [name: "{}\n"]))
    #expect(refused.hasPrefix("\(name): OneGate holds the one configuration"), "\(refused)")
  }
}

/// A package of the repository's own folder, so npm needs no network.
@Test func thePackagesTheTypesComeFromAreInstalledFromTheLock() throws {
  let files = [
    "web/package.json":
      #"{ "type": "module", "dependencies": { "dep": "file:../dep" } }"# + "\n",
    "web/package-lock.json": """
    {
      "name": "web", "lockfileVersion": 3, "requires": true,
      "packages": {
        "": { "dependencies": { "dep": "file:../dep" } },
        "../dep": { "version": "1.0.0" },
        "node_modules/dep": { "resolved": "../dep", "link": true }
      }
    }

    """,
    "web/tsconfig.json": tsconfig(),
    "web/a.ts": "import { dep } from \"dep\";\n\nexport const a: string = dep;\n",
    "dep/package.json":
      #"{ "name": "dep", "version": "1.0.0", "type": "module", "exports": { "types": "./dep.d.mts" } }"#
      + "\n",
    "dep/dep.d.mts": "export declare const dep: string;\n",
    "dep/tsconfig.json": tsconfig(),
  ]
  let unignored = try #require(try refusal(of: files))
  #expect(unignored.hasPrefix("web/node_modules is not in .gitignore"), "\(unignored)")
  let said = try refusal(of: files.merging([".gitignore": "node_modules/\n"]) { $1 })
  #expect(said == nil)
}

@Test func javaScriptIsHeldToTheRulesThatAskForNoType() throws {
  let untyped = "const page = JSON.parse(\"{}\");\ndocument.title = page.title;\n"
  let said = try refusal(of: ["page.js": untyped])
  #expect(said == nil)
  let refused = try #require(try refusal(of: project.merging(["page.ts": untyped]) { $1 }))
  #expect(refused.contains("[no-unsafe-assignment]"), "\(refused)")
  #expect(refused.contains("[no-unsafe-member-access]"), "\(refused)")
  let saidOfAGlobal = try refusal(of: ["page.js": "globalThis.htmx.process(document.body);\n"])
  #expect(saidOfAGlobal == nil)
  // tsc reads no JavaScript
  let saidOfAMisspeltOne = try refusal(of: ["page.js": "documnt.title = \"a\";\n"])
  #expect(
    saidOfAMisspeltOne?.contains(
      "'documnt' is not defined. [no-undef]")
      == true, "\(saidOfAMisspeltOne ?? "taken")")
}

@Test func aFileOxlintSkipsForItsNameIsRefused() throws {
  for name in ["a-min.js", "a_min.js", "vendor.min.mjs"] {
    let said = try refusal(of: [name: "debugger;\n"])
    #expect(
      said
        == "\(name): oxlint reads no file of such a name, as minified: name one published minified *.min.js, and one "
        + "written by hand another way")
  }
}

/// node:test's runner awaits what `test` answers; any other promise is the caller's.
@Test func aTestOfNodesRunnerIsNotAwaited() throws {
  let files = project.merging([
    ".gitignore": "node_modules/\n",
    "a.test.ts": "import { test } from \"node:test\";\n\ntest(\"a\", () => {});\n",
  ]) { $1 }
  try inRepository(files) { folder in
    // what @types/node declares of it
    try write(
      [
        "node_modules/@types/node/package.json":
          #"{ "name": "@types/node", "version": "1.0.0", "types": "index.d.ts" }"#,
        "node_modules/@types/node/index.d.ts":
          "declare module \"node:test\" {\n  export function test(name: string, run: () => void): Promise<void>;\n}\n",
        "tsconfig.json": tsconfig().replacingOccurrences(
          of: #""types": []"#, with: #""types": ["node"]"#),
      ], in: folder)
    try refuseWhatIsNotTheStandard(repository: folder)
  }
}

@Test func aLineIsAtMost120ColumnsWide() throws {
  func line(_ columns: Int) -> String {
    let around = "export const  = [1, 2];"
    return "export const \(String(repeating: "a", count: columns - around.count)) = [1, 2];\n"
  }
  let said = try refusal(of: project.merging(["a.ts": line(120)]) { $1 })
  #expect(said == nil)
  let saidOfALongerLine = try refusal(of: project.merging(["a.ts": line(121)]) { $1 })
  #expect(saidOfALongerLine?.contains("[format]") == true, "\(saidOfALongerLine ?? "taken")")
}

@Test func referencesOfATsconfigAreRefusedByName() throws {
  let refused = try #require(
    try refusal(
      of: project.merging([
        "a.ts": "export const a = 1;\n",
        "tsconfig.json": tsconfig().replacingOccurrences(
          of: " } }", with: " }, \"references\": [{ \"path\": \"./lib\" }] }"),
        "lib/tsconfig.json": tsconfig(), "lib/b.ts": "export const b = 1;\n",
      ]) { $1 }))
  #expect(refused.hasPrefix("tsconfig.json has references, which tsc takes"), "\(refused)")
}

@Test func declarationsWrittenByHandAreChecked() throws {
  let files = project.merging([
    "a.ts": "export const a = 1;\n", "b.d.ts": "export declare const b: Missing;\n",
  ]) { $1 }
  let said = try refusal(of: files)
  #expect(said?.contains("b.d.ts(1,25): error TS2304") == true, "\(said ?? "taken")")
  let skipping = files.merging(["tsconfig.json": tsconfig(and: ", \"skipLibCheck\": true")]) { $1 }
  let saidOfTheSkipped = try refusal(of: skipping)
  #expect(
    saidOfTheSkipped?.hasPrefix("b.d.ts\ntsc checks none of the declarations above")
      == true, "\(saidOfTheSkipped ?? "taken")")
}

@Test func aFaultInAPackagesOwnDeclarationsIsNotTheRepositorys() throws {
  let files = project.merging([
    ".gitignore": "node_modules/\n",
    "a.ts": "import { p } from \"p\";\n\nexport const a: string = p;\n",
  ]) { $1 }
  try inRepository(files) { folder in
    try write(
      [
        "node_modules/p/package.json":
          #"{ "name": "p", "version": "1.0.0", "type": "module", "types": "./i.d.ts" }"#,
        "node_modules/p/i.d.ts":
          "export declare const p: string;\nexport declare const q: Missing;\n",
      ], in: folder)
    try refuseWhatIsNotTheStandard(repository: folder)
  }
}

@Test func aLinkToAFileOfTheProgramIsInIt() throws {
  try inRepository(project.merging(["a.ts": "export const a = 1;\n"]) { $1 }) { folder in
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/b.ts", withDestinationPath: "a.ts")
    try refuseWhatIsNotTheStandard(repository: folder)
  }
}

/// What a package's script built in node_modules is the repository's: the gate never replaces it.
@Test func packagesThatAreNotTheLocksAreRefusedAndLeftAsTheyAre() throws {
  func lock(_ version: String) -> String {
    #"{ "lockfileVersion": 3, "packages": { "node_modules/p": { "version": "\#(version)" } } }"#
      + "\n"
  }
  let files = [
    ".gitignore": "node_modules/\n", "package.json": "{}\n", "package-lock.json": lock("2.0.0"),
    "site.css": ".a {\n  color: red;\n}\n",
  ]
  try inRepository(files) { folder in
    try write(
      ["node_modules/.package-lock.json": lock("1.0.0"), "node_modules/p/built.txt": "a\n"],
      in: folder)
    #expect {
      try refuseWhatIsNotTheStandard(repository: folder)
    } throws: {
      "\($0)"
        == "node_modules/p is 1.0.0, and the lock names 2.0.0\nnode_modules is not what package-lock.json names: run npm "
        + "ci in the repository's root"
    }
    #expect(FileManager.default.fileExists(atPath: "\(folder)/node_modules/p/built.txt"))
    try write(["node_modules/.package-lock.json": lock("2.0.0")], in: folder)
    try refuseWhatIsNotTheStandard(repository: folder)
  }
}

@Test func thePackagesAreInstalledWithNoScriptRun() {
  #expect(npmInstall.contains("--ignore-scripts"))
}

/// A configuration git ignores configures a tool that is run by hand all the same.
@Test func aConfigurationGitIgnoresIsRefusedToo() throws {
  let said = try refusal(of: [".gitignore": "biome.json\n"])
  #expect(said == nil)
  try inRepository([".gitignore": "biome.json\n"]) { folder in
    try write(["biome.json": "{}\n"], in: folder)
    #expect(throws: Refused.self) { try refuseWhatIsNotTheStandard(repository: folder) }
  }
}

/// A release of oxlint that brings a correctness rule brings it here too.
@Test func everyCorrectnessRuleOfOxlintIsOn() throws {
  struct Rule: Decodable {
    let scope: String
    let value: String
    let category: String
  }
  struct Configuration: Decodable {
    let plugins: [String]
    let rules: [String: Rest]
    struct Rest: Decodable { init(from decoder: any Decoder) throws {} }
  }
  let rules = try JSONDecoder().decode(
    [Rule].self,
    from: Data(try answer([PinnedTool.oxlint.fetched(), "--rules", "--format=json"]).utf8))
  let configuration = try JSONDecoder().decode(
    Configuration.self, from: Data(oxlintConfiguration.utf8))
  // a rule of ESLint's that typescript-eslint has too is on by either name
  let on = Set(
    configuration.rules.keys.map { $0.split(separator: "/").last.map(String.init) ?? $0 })
  let off = rules.filter {
    $0.category == "correctness" && (configuration.plugins + ["eslint"]).contains($0.scope)
      && !on.contains($0.value)
  }
  #expect(off.map { "\($0.scope)/\($0.value)" }.sorted() == [])
}

/// With no types of what a file imports, oxlint passes a promise not awaited and says nothing.
@Test func javaScriptWhoseImportsHaveNoTypesIsRefused() throws {
  let script = """
    import { go } from "p";

    go();

    """
  let alone = try #require(try refusal(of: ["a.mjs": script]))
  #expect(
    alone.hasPrefix("a.mjs\nno tsconfig.json's program holds the JavaScript above"), "\(alone)")
  let files = [
    ".gitignore": "node_modules/\n", "a.mjs": script,
    "tsconfig.json": tsconfig(and: ", \"allowJs\": true"),
  ]
  try inRepository(files) { folder in
    func refused() -> String {
      do { try refuseWhatIsNotTheStandard(repository: folder) } catch { return "\(error)" }
      return "taken"
    }
    #expect(
      refused().hasPrefix("a.mjs(1,20): error TS2307: Cannot find module 'p'"), "\(refused())")
    try write(
      [
        "node_modules/p/package.json": #"{ "name": "p", "version": "1.0.0", "main": "i.js" }"#,
        "node_modules/p/i.js": "exports.go = async () => {};\n",
      ], in: folder)
    #expect(refused().hasPrefix("a.mjs(1,20): error TS7016:"), "\(refused())")
    try write(
      ["node_modules/p/i.d.ts": "export declare function go(): Promise<void>;\n"], in: folder)
    #expect(refused().hasPrefix("a.mjs:3: Promises must be awaited"), "\(refused())")
    try write(["a.mjs": script.replacingOccurrences(of: "go();", with: "await go();")], in: folder)
    #expect(refused() == "taken")
    let function = "\nfunction run(page) {\n  page.go();\n}\nrun({ go });\n"
    try write(["a.mjs": "import { go } from \"p\";\n" + function], in: folder)
    #expect(refused().hasPrefix("a.mjs(3,14): error TS7006: Parameter 'page'"), "\(refused())")
    let typed = "\n/** @param {{ go: () => Promise<void> }} page */" + function
    try write(["a.mjs": "import { go } from \"p\";\n" + typed], in: folder)
    #expect(refused().hasPrefix("a.mjs:5: Promises must be awaited"), "\(refused())")
  }
}

/// oxlint takes a promise with a `catch` as handled, and what follows does not wait for it.
@Test(arguments: [
  ("a().catch(() => null);", true), ("await a().catch(() => null);", false),
  ("void a().catch(() => null);", false),
])
func aPromiseWithACatchIsAwaited(line: String, refused: Bool) throws {
  let said = try refusal(
    of: project.merging([
      "a.ts": "const a = async (): Promise<null> => await Promise.resolve(null);\n\n\(line)\n"
    ]) { $1 })
  if refused {
    let said = try #require(said)
    #expect(said.contains("a.ts:3: "))
    #expect(said.contains("[catch-is-awaited]"))
  } else {
    #expect(said == nil)
  }
}

@Test(arguments: [
  ("import { a } from \"a\";\n", true), ("import \"./a.js\";\n", true),
  ("import {\n  a,\n} from \"a\";\n", true), ("export { a } from \"a\";\n", true),
  ("const a = await import(\"a\");\n", true), ("const a = require(\"a\");\n", true),
  ("console.log(import.meta.url);\n", false), ("importAll();\n", false),
  ("const from = \"a\";\n", false),
])
func anImportIsSeenAsItIsWritten(text: String, imports: Bool) {
  #expect(importsAModule(text) == imports)
}

/// The comparison given for strings sorts as `sort()` with none does, where localeCompare sorts by a language.
@Test func theFixOfASortWithNoOrderKeepsTheOrderAndIsTaken() throws {
  let order = "(a, b) => Number(a > b) - Number(a < b)"
  #expect(oxlintFixes["require-array-sort-compare"]?.contains(order) == true)
  let said = try refusal(of: ["a.js": "export const sorted = [\"b\", \"A\"].toSorted(\(order));\n"])
  #expect(said == nil)
}

@Test func theEnvironmentIsReadInEnvironmentTsAlone() throws {
  let read = "const a = process.env[\"A\"];\nconsole.log(a);\n"
  let said = try refusal(of: ["a.js": read])
  #expect(
    said
      == "a.js:1: Disallowed usage of `process.env`. [no-process-env]\n"
      + "  fix: read it in a file named environment.ts, which exports each value by its name; a tool's *.config.ts may "
      + "read it too\noxlint reports the above")
  let saidOfThoseThatMay = try refusal(of: ["environment.js": read, "b.config.js": read])
  #expect(saidOfThoseThatMay == nil)
}

/// What the standard says of a.ts in a repository whose @types/node declares node's assert.
private func refusalWithNodesAssert(_ source: String) throws -> String? {
  let files = project.merging([".gitignore": "node_modules/\n", "a.ts": source]) { $1 }
  return try inRepository(files) { folder in
    let assert =
      "export function ok(value: unknown, message?: string): asserts value;\n"
      + "export function equal(got: unknown, want: unknown): void;\n"
    try write(
      [
        "node_modules/@types/node/package.json":
          #"{ "name": "@types/node", "version": "1.0.0", "types": "index.d.ts" }"#,
        "node_modules/@types/node/index.d.ts": """
        declare module "node:assert/strict" {
          function assert(value: unknown, message?: string): asserts value;
          namespace assert { \(assert) }
          export = assert;
        }

        """,
        "tsconfig.json": tsconfig(and: ", \"esModuleInterop\": true").replacingOccurrences(
          of: #""types": []"#, with: #""types": ["node"]"#),
      ], in: folder)
    do { try refuseWhatIsNotTheStandard(repository: folder) } catch let refused as Refused {
      return "\(refused)"
    }
    return nil
  }
}

/// A condition alone fails without its value, where a message holds it; `assert.ok` stays, as it narrows a type.
@Test(arguments: [
  ("assert.ok(a === 2);", true), ("assert(a === 2);", true),
  ("assert.ok(a === 2, `got ${String(a)}`);", false), ("assert.equal(a, 2);", false),
])
func anAssertionOfAConditionHasAMessage(line: String, refused: Bool) throws {
  let said = try refusalWithNodesAssert(
    "import assert from \"node:assert/strict\";\n\nconst a = Number(\"2\");\n\(line)\n")
  let want =
    "a.ts:4: \(line.dropLast()): an assertion of a condition fails without saying a value [assert-with-a-message]\n  fix: "
  #expect(refused ? said?.hasPrefix(want) == true : said == nil, "\(said ?? "taken")")
}

@Test func nodesAssertIsImportedInOneWay() throws {
  let said = try refusalWithNodesAssert(
    "import { ok } from \"node:assert/strict\";\n\nok(Number(\"2\"), \"two\");\n")
  #expect(
    said?.contains("write import assert from \"node:assert/strict\"") == true, "\(said ?? "taken")")
}

/// Each rule ast-grep is given has its fix, named by the rule's id less its language, and each fix a rule.
@Test func eachAstGrepRuleHasAFixOfItsName() {
  let ids = astGrepRules.split(separator: "\n").filter { $0.hasPrefix("id: ") }.map {
    $0.dropFirst(4)
  }
  let named = ids.map { id in astGrepFixes.keys.filter { id.hasPrefix("\($0)-") } }
  #expect(named.allSatisfy { $0.count == 1 }, "\(Array(zip(ids, named)))")
  #expect(Set(named.joined()) == Set(astGrepFixes.keys))
}
