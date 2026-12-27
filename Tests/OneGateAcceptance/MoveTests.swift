import Foundation
import OneGate
import OneGateFixtures
import Testing

// `one-gate format` in a repository whose gate `onegate` runs still: a repository with a file of each kind, moved by the
// program, and its whole tree compared, so that a file changed that was to stay is seen too.

private let picture = Data([0x89, 0x50, 0x00]) + Data("onegate".utf8)
/// A line in Latin-1, whose é is no UTF-8.
private let latin = Data("caf".utf8) + Data([0xE9]) + Data("\tonegate test\u{0C}\r\n".utf8)
private let movedLatin = Data("caf".utf8) + Data([0xE9]) + Data("\tone-gate test\u{0C}\r\n".utf8)
/// Binaries that git takes for texts: a NUL far from the start, and none at all.
private let binaries = [
  "late.pdf": Data("onegate\n\(String(repeating: "x", count: 9000))".utf8) + Data([0]),
  "control.font": Data("onegate ".utf8) + Data([0xE9, 0x01]),
  "delete.font": Data("onegate ".utf8) + Data([0xE9, 0x7F]),
]
private let migration = "-- applied by onegate\n"

/// Laid out as the standard has it, before and after: the longer name takes one line of it over the bound.
private let description = """
  {
    "systems": ["linux", "macOS"],
    "frozen": {
      "migrations/0001.sql": "1fcdec05df05fefb917f4f561a8f2b1a46a44c0b6a70e9dafb13d9493905b55f",
      "migrations/onegate.sql": "cf030cd7924b3953614633097afc7141a63b442f6219d0c35cf77fc9e54f47d0"
    },
    "parts": [
      {
        "part": "app",
        "steps": [
          {
            "step": "unit",
            "why": "its test reads onegate.json",
            "run": ["sh", "-c", "onegate version >/dev/null 2>&1; test -e app/notes || test -e onegate.json || exit 12"],
            "reads": ["app", "onegate.json"],
            "fix": "mend it"
          }
        ]
      }
    ]
  }

  """
private let movedDescription = """
  {
    "systems": ["linux", "macOS"],
    "frozen": {
      "migrations/0001.sql": "1fcdec05df05fefb917f4f561a8f2b1a46a44c0b6a70e9dafb13d9493905b55f",
      "migrations/onegate.sql": "cf030cd7924b3953614633097afc7141a63b442f6219d0c35cf77fc9e54f47d0"
    },
    "parts": [
      {
        "part": "app",
        "steps": [
          {
            "step": "unit",
            "why": "its test reads one-gate.json",
            "run": [
              "sh",
              "-c",
              "one-gate version >/dev/null 2>&1; test -e app/notes || test -e one-gate.json || exit 12"
            ],
            "reads": ["app", "one-gate.json"],
            "fix": "mend it"
          }
        ]
      }
    ]
  }

  """

private let workflow = """
  name: gate
  on:
    push:
      branches: [main]
  permissions:
    contents: write
  jobs:
    gate:
      uses: at-least/OneGate/.github/workflows/gate-on-github.yml@released
      with:
        systems: '["Linux"]'

  """

private let instructions = """
  # App

  - OneGate holds this repository: `onegate test` before each commit (https://github.com/at-least/OneGate).
  - Its lock is in ~/.cache/onegate/locks, and `onegate-settled-iPhone 17 27.2` is its simulator.
  - onegate is one-gate now.
  - onegateTest, my_onegate and onegate2 are other names; "\\nonegate test" ends an escape.
  - not-onegate, onegate.reads and "onegate" hold the word, and 用 onegate 跑 does.
  - ONEGATE_CONTAINER is a variable.
  - An `onegate test` reads an "onegate.json", an *onegate* and an  (`onegate`); we can onegate, by an at-least/OneGate or an
    onegate.

  """

/// Each text before and after, by its path; nil where it stays as it is.
private let texts: KeyValuePairs<String, (before: String, after: String?)> = [
  ".github/workflows/gate.yml": (
    workflow, workflow.replacing("at-least/OneGate/", with: "at-least/one-gate/")
  ),
  ".claude/rules/gate.md": ("Run onegate test.\n", "Run one-gate test.\n"),
  ".gitattributes": (
    "# onegate's\nsecrets/onegate.key filter=git-crypt\n*.dat binary\n",
    "# one-gate's\nsecrets/onegate.key filter=git-crypt\n*.dat binary\n"
  ),
  ".gitignore": ("left/\n/onegate.env\n", nil),
  ".gitmodules": (
    "[submodule \"onegate\"]\n\tpath = inner\n\turl = https://github.com/at-least/OneGate\n",
    "[submodule \"onegate\"]\n\tpath = inner\n\turl = https://github.com/at-least/one-gate\n"
  ),
  "AGENTS.md": (
    instructions,
    """
    # App

    - OneGate holds this repository: `one-gate test` before each commit (https://github.com/at-least/one-gate).
    - Its lock is in ~/.cache/onegate/locks, and `onegate-settled-iPhone 17 27.2` is its simulator.
    - onegate is one-gate now.
    - onegateTest, my_onegate and onegate2 are other names; "\\nonegate test" ends an escape.
    - not-one-gate, one-gate.reads and "one-gate" hold the word, and 用 one-gate 跑 does.
    - ONEGATE_CONTAINER is a variable.
    - A `one-gate test` reads a "one-gate.json", a *one-gate* and a  (`one-gate`); we can one-gate, by an at-least/one-gate or an
      one-gate.

    """
  ),
  "a.dat": ("onegate\n", nil),
  "app/a.swift": (
    """
    /// Of onegate.
    let words = [
      "onegate", "test", "--all", "--note", "--unattended", "and", "a", "few", "more", "words in a row",
    ]

    """,
    """
    /// Of one-gate.
    let words = [
      "one-gate", "test", "--all", "--note", "--unattended", "and", "a", "few", "more",
      "words in a row",
    ]

    """
  ),
  "app/api.swift": (
    "// Code generated by onegate; DO NOT EDIT.\nlet  a=1\n",
    "// Code generated by one-gate; DO NOT EDIT.\nlet  a=1\n"
  ),
  "app/windows.txt": ("onegate a\r\n\r\nb onegate", "one-gate a\r\n\r\nb one-gate"),
  "docs/onegate-notes.md": ("Nothing.\n", nil),
  "left/ignored.txt": ("onegate\n", nil),
  "marked.txt": ("\u{FEFF}onegate\n", "\u{FEFF}one-gate\n"),
  "migrations/0001.sql": (migration, nil),
  "migrations/onegate.sql": ("-- two\n", nil),
  "onegate.env": ("KEY=onegate\n", nil),
  "one.min.js": ("run('onegate')\n", "run('one-gate')\n"),
  "plans/onegate/move.md": ("Nothing.\n", nil),
  "scripts/gate.sh": (
    "#!/bin/sh\nset -eu\nonegate test --all\n", "#!/bin/sh\nset -eu\none-gate test --all\n"
  ),
  "secrets/onegate.key": ("a secret of onegate\n", nil),
  "testdata/said.txt": ("gate: onegate 0.42.1\n", "gate: one-gate 0.42.1\n"),
]

/// What is at each path of a folder but in a .git: a file's text and whether it runs, or where a link leads.
private func tree(of folder: String) throws -> [String: String] {
  var found: [String: String] = [:]
  for path in try FileManager.default.subpathsOfDirectory(atPath: folder)
  where !path.split(separator: "/").contains(".git") {
    let file = "\(folder)/\(path)"
    if let target = try? FileManager.default.destinationOfSymbolicLink(atPath: file) {
      found[path] = "-> \(target)"
    } else if let bytes = FileManager.default.contents(atPath: file) {
      found[path] =
        (FileManager.default.isExecutableFile(atPath: file) ? "runs: " : "")
        + (String(validating: bytes, as: UTF8.self) ?? "\(Array(bytes))")
    }
  }
  return found
}

/// A repository `onegate` runs, with a file of each kind; notes.md is not added to git, and one was changed since the
/// last commit.
private func inARepositoryToMove<Result>(_ work: (String) throws -> Result) throws -> Result {
  try inRepository([".gitignore": "left/\n"]) { folder in
    try write(
      Dictionary(uniqueKeysWithValues: texts.map { ($0.key, $0.value.before) }), in: folder)
    try write(
      ["onegate.json": description, "onegate.Dockerfile": "# onegate's\nFROM debian:13\n"],
      in: folder)
    try picture.write(to: URL(fileURLWithPath: "\(folder)/picture.png"))
    try latin.write(to: URL(fileURLWithPath: "\(folder)/latin.txt"))
    for (name, bytes) in binaries {
      try bytes.write(to: URL(fileURLWithPath: "\(folder)/\(name)"))
    }
    try makeExecutable("\(folder)/scripts/gate.sh")
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/link", withDestinationPath: "onegate.json")
    try git(["init", "--quiet", "inner"], in: folder)
    try write(["a": "onegate\n"], in: "\(folder)/inner")
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/inner/0", withDestinationPath: "gone")
    try commit("inner", in: "\(folder)/inner")
    try write(["docs/onegate-notes.md": "Something.\n"], in: folder)
    try commit("a gate", in: folder)
    try write(["docs/onegate-notes.md": "Nothing.\n", "notes.md": "onegate"], in: folder)
    return try work(folder)
  }
}

/// The tree of that repository once it has moved, from its tree before: each path that is not named here is as it was.
private func moved(_ before: [String: String]) -> [String: String] {
  var after = before
  for (path, text) in texts {
    if let new = text.after { after[path] = (path.hasSuffix(".sh") ? "runs: " : "") + new }
  }
  after["latin.txt"] = "\(Array(movedLatin))"
  after["notes.md"] = "one-gate"
  after["one-gate.Dockerfile"] = "# one-gate's\nFROM debian:13\n"
  after["one-gate.json"] = movedDescription
  after["onegate.Dockerfile"] = nil
  after["onegate.json"] = nil
  return after
}

private func root(of folder: String) throws -> String {
  try gitAnswer(["rev-parse", "--show-toplevel"], in: folder)
}

@Test func formatMovesARepositoryFromTheFormerProgramAndSaysWhatItLeft() throws {
  try inARepositoryToMove { folder in
    let before = try tree(of: folder)
    let ran = try oneGate("format", in: folder)
    #expect(ran.end == .exited(0), "\(ran.log)")
    let whole = """
      gate: \(try root(of: folder)) has onegate.json and no one-gate.json, so it moves from onegate to one-gate
      gate: git shows these as changed or untracked already, by other work or by a move that was stopped; they are written like the others, and one commit of it all would take them in, so keep out of it what is no part of the move:
      docs/onegate-notes.md
      notes.md
      gate: .claude/rules/gate.md: one-gate written in 1 line
      gate: .gitattributes: one-gate written in 1 line
      gate: .github/workflows/gate.yml: one-gate written in 1 line
      gate: .gitmodules: one-gate written in 1 line
      gate: AGENTS.md: one-gate written in 4 lines
      gate: app/a.swift: one-gate written in 2 lines
      gate: app/api.swift: one-gate written in 1 line
      gate: app/windows.txt: one-gate written in 2 lines
      gate: latin.txt: one-gate written in 1 line
      gate: marked.txt: one-gate written in 1 line
      gate: notes.md: one-gate written in 1 line
      gate: one.min.js: one-gate written in 1 line
      gate: onegate.Dockerfile: one-gate written in 1 line
      gate: onegate.json: one-gate written in 3 lines
      gate: scripts/gate.sh: one-gate written in 1 line
      gate: testdata/said.txt: one-gate written in 1 line
      gate: onegate.Dockerfile renamed one-gate.Dockerfile
      gate: onegate.json renamed one-gate.json
      gate: left, as what both programs share on a machine keeps its name until every repository has moved; what else such a line says of onegate is yours to write:
      AGENTS.md:4: - Its lock is in ~/.cache/onegate/locks, and `onegate-settled-iPhone 17 27.2` is its simulator.
      gate: left, as it names both programs already:
      AGENTS.md:5: - onegate is one-gate now.
      gate: left, as by the name there git ignores or encrypts a file or finds a submodule, or the gate holds a file as frozen, and that file keeps its name, while the other texts that name it were written: put the old name back in those, or rename the file in every checkout and change this line:
      .gitattributes:2: secrets/onegate.key filter=git-crypt
      .gitignore:2: /onegate.env
      .gitmodules:1: [submodule "onegate"]
      one-gate.json:5: "migrations/onegate.sql": "cf030cd7924b3953614633097afc7141a63b442f6219d0c35cf77fc9e54f47d0"
      gate: left, as onegate is part of a longer name there, by the letter, the digit or the underscore beside it, or stands behind an escape as \\n, or in capitals, as in a variable's name, where one-gate has ONE_GATE: write it yourself where it is the program:
      AGENTS.md:6: - onegateTest, my_onegate and onegate2 are other names; "\\nonegate test" ends an escape.
      AGENTS.md:8: - ONEGATE_CONTAINER is a variable.
      gate: left whole, though it holds onegate: "frozen" of one-gate.json names it, so no mend may change it:
      migrations/0001.sql
      gate: left whole, though it holds onegate: a secret of git-crypt's, so no line of it is shown:
      secrets/onegate.key
      gate: left whole, though it holds onegate: a binary file, by its bytes or by .gitattributes:
      a.dat
      control.font
      delete.font
      late.pdf
      picture.png
      gate: left whole, though it holds onegate: a symbolic link to what is named so: make it anew where that was renamed:
      link -> onegate.json
      gate: left whole, though it holds onegate: a repository of its own, which moves by itself:
      inner
      gate: the name stays, as a secret of git-crypt's is encrypted by it, "frozen" of one-gate.json holds a file by it, or a plan's review is of it: put it back in each text that says one-gate for it now:
      migrations/onegate.sql
      plans/onegate
      secrets/onegate.key
      gate: the name is left, as what names it cannot be known: git mv it, or mend each text that says one-gate for it now:
      docs/onegate-notes.md
      gate: one-gate stood in it already, so a line of it that named onegate alone was written too, and may have been about the program before: read its diff whole:
      AGENTS.md
      gate: changed during this run, by the layout or by another's save: app/a.swift one-gate.json
      gate: the repository has moved to one-gate: mend what is left above where it is to say one-gate, then run one-gate test, then git add -A and one commit of it all
      """
    #expect(ran.log == whole)
    #expect(try tree(of: folder) == moved(before))
    // what git keeps out or encrypts is so still, as all of it is committed next
    #expect(
      try gitAnswer(["check-attr", "filter", "secrets/onegate.key"], in: folder)
        == "secrets/onegate.key: filter: git-crypt")
    #expect(
      try gitAnswer(["ls-files", "--others", "--exclude-standard"], in: folder) == "notes.md")
    // the renames alone are staged, which is why the last line names git add
    #expect(
      try gitAnswer(["diff", "--cached", "--name-status", "--find-renames"], in: folder)
        == "R100\tonegate.Dockerfile\tone-gate.Dockerfile\nR100\tonegate.json\tone-gate.json")
    let standard = try oneGate("standard", in: folder)
    #expect(standard.end == .exited(0), "\(standard.log)")

    // the word is no rule of the standard yet, so one that a branch brings later stays
    try write(["later.md": "onegate\n"], in: folder)
    let again = try oneGate("format", in: folder)
    #expect(again.end == .exited(0), "\(again.log)")
    #expect(
      again.log
        == "gate: the layout changed no file, as every one was laid out as the standard has it already\n\(lastOfAFormat)"
    )
    #expect(try tree(of: folder) == moved(before).merging(["later.md": "onegate\n"]) { $1 })
  }
}

/// The description says that the repository has not moved, so it is renamed once all else is written: by then the next run
/// has found what this one left.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root writes in a folder whatever its rights, so nothing there is refused: run this test as another user"
  ))
func aMoveThatStoppedMidwayIsFinishedByTheNext() throws {
  let whole = try inARepositoryToMove { folder in
    #expect(try oneGate("format", in: folder).end == .exited(0))
    return try tree(of: folder)
  }
  try inARepositoryToMove { folder in
    func allow(_ mode: Int) throws {
      try FileManager.default.setAttributes(
        [.posixPermissions: mode], ofItemAtPath: "\(folder)/scripts")
    }
    try allow(0o555)
    defer { #expect(throws: Never.self) { try allow(0o755) } }
    let stopped = try oneGate("format", in: folder)
    #expect(stopped.end == .exited(1), "\(stopped.log)")
    #expect(
      stopped.log.hasSuffix(
        "\none-gate: scripts/gate.sh cannot be written: Permission denied: mend that (a new file is put in its place, so "
          + "this user has to be allowed to write in its folder) and run one-gate format again, which writes it and the "
          + "files after it: onegate.json is renamed once all are written"),
      "\(stopped.log)")
    let midway = try tree(of: folder)
    #expect(midway["AGENTS.md"] == whole["AGENTS.md"])
    #expect(midway["testdata/said.txt"] == "gate: onegate 0.42.1\n")
    // written by then, and named as before
    #expect(midway["onegate.json"] != nil)
    #expect(midway["one-gate.json"] == nil)

    try allow(0o755)
    let finished = try oneGate("format", in: folder)
    #expect(finished.end == .exited(0), "\(finished.log)")
    #expect(try tree(of: folder) == whole)
  }
}

/// Git renames what it holds alone, and what it says of one it does not hold names no way on.
@Test func aDescriptionThatGitDoesNotHoldIsToBeAddedBeforeItMoves() throws {
  try inRepository(["app/a.md": "onegate\n"]) { folder in
    try write(["onegate.json": description], in: folder)
    let refused = try oneGate("format", in: folder)
    #expect(refused.end == .exited(1), "\(refused.log)")
    #expect(refused.log.contains("one-gate: onegate.json is not renamed one-gate.json: "))
    #expect(refused.log.contains("not under version control"), "\(refused.log)")
    #expect(
      refused.log.contains("add it (git add onegate.json)"), "\(refused.log)")
    try git(["add", "onegate.json"], in: folder)
    let moved = try oneGate("format", in: folder)
    #expect(moved.end == .exited(0), "\(moved.log)")
    #expect(try tree(of: folder) == ["app/a.md": "one-gate\n", "one-gate.json": movedDescription])
  }
}

/// Both files are renamed by then, so the next `one-gate format` is one of a repository that has moved, and says nothing of
/// the move.
@Test(arguments: [
  // a name in Swift that is written so is none
  (
    more: ["src/a.swift": "let onegate = 1\n"], reads: "src", said: "src/a.swift:1:",
    next: "mend what is said above (nothing was left), run one-gate format again"
  ),
  // the file keeps its name, and the step reads it by another
  (
    more: ["src/onegate.txt": "a\n"], reads: "src/onegate.txt", said: "src/one-gate.txt",
    next:
      "mend what is said above, and what is left above where it is to say one-gate, run one-gate format again"
  ),
])
func aMoveThatIsNotLaidOutSaysWhatIsNextAllTheSame(
  more: [String: String], reads: String, said: String, next: String
) throws {
  let description = describedGate(describedStep("unit", "exit 0", reads: reads))
  try inRepository(more.merging(["onegate.json": description]) { $1 }) { folder in
    let ran = try oneGate("format", in: folder)
    #expect(ran.end == .exited(1), "\(ran.log)")
    #expect(
      ran.log.contains("gate: onegate.json renamed one-gate.json\n"),
      "\(ran.log)")
    #expect(ran.log.contains(said), "\(ran.log)")
    #expect(
      ran.log.hasSuffix(
        "\ngate: the repository has moved to one-gate, and one-gate format refused something: \(next), then one-gate test, then git add "
          + "-A and one commit of it all"), "\(ran.log)")
  }
}

private let manifest = """
  // swift-tools-version: 6.2
  import PackageDescription

  let package = Package(name: "P")

  """

/// `folder`'s package has pins that SwiftPM goes by, whatever its manifest says by now.
private func pin(_ folder: String) throws {
  let hash = try sha256(of: "\(folder)/Package.swift")
  try write(
    ["Package.resolved": #"{"originHash": "\#(hash)", "pins": [], "version": 3}"#], in: folder)
}

/// The commands of a text that a refusal of pins is in, each after the path of its file.
private func commands(in text: String) -> [String] {
  text.split(separator: "\n").filter { $0.contains("Package.resolved: its originHash is ") }
    .compactMap { $0.components(separatedBy: "…: ").last }
}

/// The layout writes a manifest, whose pins are of another one then: one-gate format says so with the command by which
/// one-gate test then has nothing to refuse, and tells pins that were stale before as those. Where it wrote no manifest it
/// says nothing of pins.
@Test func formatSaysWhichPinsAreStaleForTheManifestItWrote() throws {
  let gate = describedGate(describedStep("unit", "exit 0"))
  let files = [
    ".gitignore": ".build/\n", "src/a": "1\n", "one-gate.json": gate,
    "fits/Package.swift": manifest.replacing(" = ", with: "="), "stale/Package.swift": manifest,
  ]
  try inRepository(files) { folder in
    try pin("\(folder)/fits")
    try write(
      ["Package.resolved": #"{"originHash": "00", "pins": [], "version": 3}"#],
      in: "\(folder)/stale")
    let ran = try oneGate("format", in: folder)
    let text = ran.log
    #expect(ran.end == .exited(0), "\(text)")
    let parts = text.components(separatedBy: "SwiftPM did not go by these before this run either")
    try #require(parts.count == 2, "\(text)")
    #expect(parts[0].contains("run the command of each:\nfits/Package.resolved: "), "\(text)")
    #expect(!parts[0].contains("stale/Package.resolved"), "\(text)")
    #expect(parts[1].contains("run the command of each:\nstale/Package.resolved: "), "\(text)")
    #expect(!parts[1].contains("fits/Package.resolved"), "\(text)")

    let standard = try oneGate("standard", in: folder).log
    #expect(commands(in: standard) == commands(in: text), "\(standard)")
    let again = try oneGate("format", in: folder).log
    #expect(!again.contains("Package.resolved"), "\(again)")
    try #require(commands(in: text).count == 2, "\(text)")
    for command in commands(in: text) { _ = try answer(["sh", "-c", command], in: folder) }
    let mended = try oneGate("standard", in: folder).log
    #expect(!mended.contains("originHash"), "\(mended)")
  }
}

/// The move alone writes this manifest, as it is laid out already.
@Test func aMoveThatMakesPinsStaleNamesThemAsWhatIsLeft() throws {
  let files = [
    "src/a": "1\n", "Package.swift": manifest + "// built by onegate\n",
    "onegate.json": describedGate(describedStep("unit", "exit 0")),
  ]
  try inRepository(files) { folder in
    try pin(folder)
    try commit("pins", in: folder)
    let ran = try oneGate("format", in: folder)
    let text = ran.log
    #expect(ran.end == .exited(0), "\(text)")
    #expect(
      text.contains("run the command of each:\nPackage.resolved: its originHash is "), "\(text)")
    #expect(!text.contains("before this run either"), "\(text)")
    #expect(
      text.hasSuffix(
        "\ngate: the repository has moved to one-gate: run the command above of each Package.resolved, then run one-gate "
          + "test, then git add -A and one commit of it all"), "\(text)")
  }
}

@Test func aMoveThatLeavesNothingAsksForNoMendOfIt() throws {
  let description = describedGate(describedStep("unit", "exit 0"))
  try inRepository(["src/a.md": "onegate\n", "onegate.json": description]) { folder in
    let ran = try oneGate("format", in: folder)
    #expect(ran.end == .exited(0), "\(ran.log)")
    #expect(
      ran.log == """
        gate: \(try root(of: folder)) has onegate.json and no one-gate.json, so it moves from onegate to one-gate
        gate: src/a.md: one-gate written in 1 line
        gate: onegate.json renamed one-gate.json
        gate: the layout changed no file, as every one was laid out as the standard has it already
        gate: the repository has moved to one-gate, and nothing was left: run one-gate test, then git add -A and one commit of it all
        """)
  }
}
