import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// What `one-gate format` leaves of the files it lays out, whatever comes while it does.

/// Runs `one-gate format` in a repository of `files` and a gate's description, with a stand-in for each program that
/// `standIns` names: OneGate's own tool of that name, by its path under a home of the run's own, or one looked for on the
/// PATH (`swift`, `java`). Each runs its script, `$repository` the repository. Biome's reports no finding, unless the
/// script writes one of its own to `$report`. A program asked as a linter, once the files are laid out, runs none of its
/// script: it answers as `asLinters` has it, or that it finds nothing. `first` is a command of the shell that starts the run, run before it in the
/// repository.
private func format<Seen>(
  _ files: [String: String], by standIns: [String: String], asLinters: [String: String] = [:],
  first: String? = nil, adding variables: [String: String] = [:],
  _ look: (_ folder: String, _ ended: (end: End, log: String)) throws -> Seen
) throws -> Seen {
  let gate = ["src/a": "", "one-gate.json": describedGate(describedStep("unit", "true"))]
  return try inRepository(gate.merging(files) { $1 }) { folder in
    let environment = try standingIn(standIns, asLinters: asLinters, for: folder)
      .merging(variables) { $1 }
    return try look(
      folder, try oneGate("format", in: folder, environment: environment, first: first))
  }
}

/// How the words of a run as a linter begin or what they hold, as a pattern of the shell's, and what the program prints
/// where it finds nothing.
private let runsAsALinter = [
  "swift": (words: "'format lint '*", findsNothing: ":"),
  "biome": (words: "'check --max-diagnostics'*", findsNothing: ":"),
  "ruff": (words: "*' --ignore-noqa '*|'format --check '*", findsNothing: "echo '[]'"),
  "shfmt": (words: "'--list '*", findsNothing: ":"),
]

/// Writes each stand-in, and answers the environment in which they are found.
private func standingIn(
  _ standIns: [String: String], asLinters: [String: String] = [:], for repository: String
) throws -> [String: String] {
  let (home, programs) = ("\(repository)/../home", "\(repository)/../programs")
  let tools = [PinnedTool.biome, .shfmt, .ruff, .shellcheck].reduce(into: [:]) { $0[$1.name] = $1 }
  var environment: [String: String] = [:]
  var standIns = standIns
  // it reads what shfmt laid out, and under a home of the run's own it would be fetched
  if standIns["shfmt"] != nil { standIns["shellcheck"] = "echo '{\"comments\": []}'" }
  for (name, script) in standIns {
    var program = "\(programs)/\(name)"
    if let tool = tools[name] {
      program = "\(home)/\(toolsFolderInHome)/\(tool.name)-\(tool.version)/unpacked/\(tool.program)"
      environment["HOME"] = home
      environment["CFFIXED_USER_HOME"] = home
    } else {
      let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
      environment["PATH"] = "\(programs):\(path)"
      // ktfmt's stand-in is `java`, and the standard fetches OneGate's ktfmt jar where it is not kept, before it starts
      // it: an empty file stands for the jar under the home of the run's own
      if name == "java" {
        try write(["\(jarsFolderInHome)/\(Jar.ktfmt.name)": ""], in: home)
        environment["HOME"] = home
        environment["CFFIXED_USER_HOME"] = home
      }
    }
    let report = """
      for word; do case $word in --reporter-file=*) report=${word#*=} ;; esac; done
      echo '{"diagnostics": []}' >"$report"

      """
    let asALinter = runsAsALinter[name].map {
      "case \"$*\" in \($0.words)) \(asLinters[name] ?? $0.findsNothing); exit ;; esac\n"
    }
    let text = """
      #!/bin/sh
      repository=\(quotedForTheShell(repository))
      \(name == PinnedTool.biome.name ? report : "")\(asALinter ?? "")\(script)

      """
    try write([program: text], in: "")
    try makeExecutable(program)
  }
  return environment
}

/// Each file as it stands, nil for one that is not there.
private func texts(_ files: [String], in folder: String) throws -> [String?] {
  try files.map { file in
    let path = "\(folder)/\(file)"
    return FileManager.default.fileExists(atPath: path)
      ? try String(contentsOfFile: path, encoding: .utf8) : nil
  }
}

/// The files that OneGate made to take another's place and that stand at the root of `folder`.
private func newFilesLeft(in folder: String) throws -> [String] {
  try FileManager.default.contentsOfDirectory(atPath: folder)
    .filter { $0.hasPrefix(beginningOfANewFile) }.sorted()
}

// MARK: one path for every language

/// A formatter `one-gate format` starts, and how a stand-in for it lays out what it is given.
struct FormatterStoodInFor: CustomTestStringConvertible, Sendable {
  /// As OneGate names it.
  let name: String
  /// What the stand-in is found by.
  let program: String
  let suffix: String
  /// What the file holds before and is laid out as: any text will do for a stand-in, but swift-format's, whose files are
  /// parsed for their stops.
  let before = "\n"
  var laidOut: String { "\n\(line)\n" }
  let line: String
  /// A pass of the stand-in that lays out each file it is given, once `first` has run.
  let pass: @Sendable (_ first: String) -> String
  /// One that leaves half of what it writes, as it is killed.
  let killed: String

  var testDescription: String { name }

  private static func each(_ suffix: String, _ work: String) -> String {
    "for word; do case $word in *.\(suffix)) \(work) ;; esac; done"
  }

  /// It writes over the files that its words name.
  private static func inPlace(
    _ name: String, _ program: String, _ suffix: String, line: String, after: String = "",
    alone: String = ""
  ) -> Self {
    Self(
      name: name, program: program, suffix: suffix, line: line,
      pass: { first in
        """
        \(alone)
        \(first)
        \(each(suffix, "echo '\(line)' >>\"$word\"; \(after.isEmpty ? ":" : after)"))
        """
      }, killed: "\(alone)\n\(each(suffix, "printf half >\"$word\"")); kill -KILL $$")
  }

  static let all: [Self] = {
    let linux: [Self] = [
      // ktfmt is run until a pass changes nothing, which its status tells
      Self(
        name: "ktfmt", program: "java", suffix: "kt", line: "// laid out",
        pass: { first in
          """
          [ -e "$repository/.git/ran" ] && exit 0
          : >"$repository/.git/ran"
          \(first)
          \(each("kt", "echo '// laid out' >>\"$word\"; echo \"Done formatting $word\""))
          exit 1
          """
        }, killed: "\(each("kt", "printf half >\"$word\"")); kill -KILL $$")
    ]
    let every: [Self] = [
      inPlace("swift-format", "swift", "swift", line: "// laid out"),
      inPlace("Biome", "biome", "css", line: "/* laid out */"),
      // it is asked first which files' imports are to be sorted, and names none
      inPlace(
        "ruff", "ruff", "py", line: "# laid out",
        alone: #"case "$*" in *--output-format=json*) echo '[]'; exit ;; esac"#),
      inPlace("shfmt", "shfmt", "sh", line: "# laid out"),
    ]
    #if os(Linux)
      return every + linux
    #else
      return every
    #endif
  }()

  var files: [String: String] { ["a.\(suffix)": before, "b.\(suffix)": before] }
  func save(_ command: String) -> String { "( cd \"$repository\"; \(command) )" }
}

/// An editor or another agent may save a file while its copy is laid out, take it away, or leave it so that it cannot be
/// read: what stands there stays, whether the copy was changed or not, and the run says which it was. The file beside it
/// is laid out.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a file whatever its rights, so none is refused: run this test as another user"),
  arguments: FormatterStoodInFor.all,
  [
    ("echo late >>b.", "was changed while TOOL ran, and is left so: run one-gate format again"),
    ("rm b.", "was taken away while TOOL ran: run one-gate format again"),
    (
      "chmod 0 b.",
      "was not read again before it is written, as the system answered Permission denied: it is left as it was, so mend that "
        + "and run one-gate format again"
    ),
  ])
func aFileSavedWhileItsFormatterRunsIsLeftAsItWasSaved(
  formatter: FormatterStoodInFor, saved: (command: String, says: String)
) throws {
  let names = ["a.\(formatter.suffix)", "b.\(formatter.suffix)"]
  let late = formatter.save(saved.command + formatter.suffix)
  let (left, ended) = try format(
    formatter.files, by: [formatter.program: formatter.pass(late)]
  ) { folder, ended in
    if saved.command.hasPrefix("chmod") {
      let mode =
        try FileManager.default.attributesOfItem(atPath: "\(folder)/\(names[1])")[
          .posixPermissions] as? Int
      #expect(mode == 0)
      try FileManager.default.setAttributes(
        [.posixPermissions: 0o644], ofItemAtPath: "\(folder)/\(names[1])")
    }
    #expect(try newFilesLeft(in: folder) == [])
    return (try texts(names, in: folder), ended)
  }
  let stays: String? =
    switch saved.command.prefix(2) {
    case "ec": "\(formatter.before)late\n"
    case "rm": nil
    default: formatter.before
    }
  #expect(left == [formatter.laidOut, stays])
  #expect(ended.end == .exited(1), "\(ended.log)")
  let says = "\(names[1]) \(saved.says.replacing("TOOL", with: formatter.name))"
  #expect(ended.log.contains(says), "\(ended.log)")
}

/// A formatter leaves such a file for one laid out already, and its text of then is not what stands there.
@Test func aFileThatIsSavedThoughItsCopyIsLeftAsItWasIsToldAsNotLaidOut() throws {
  let (left, ended) = try format(
    ["a.css": "a{}\n", "b.css": "b{}\n"],
    by: ["biome": "echo 'late{}' >>\"$repository/b.css\"; echo 'a {}' >a.css"]
  ) { (try texts(["a.css", "b.css"], in: $0), $1) }
  #expect(left == ["a {}\n", "b{}\nlate{}\n"])
  #expect(ended.end == .exited(1), "\(ended.log)")
  #expect(
    ended.log.contains("b.css was changed while Biome ran, and is left so"),
    "\(ended.log)")
}

/// What it had written by then may be half of a file.
@Test(arguments: FormatterStoodInFor.all)
func aFormatterThatIsKilledLeavesEveryFileAsItWas(formatter: FormatterStoodInFor) throws {
  let (left, ended) = try format(
    formatter.files, by: [formatter.program: formatter.killed]
  ) { (try texts(formatter.files.keys.sorted(), in: $0), $1) }
  #expect(left == [formatter.before, formatter.before])
  #expect(ended.end == .exited(1), "\(ended.log)")
  #expect(
    ended.log.contains("\(formatter.name) crashed, and ended with "),
    "\(ended.log)")
}

/// ktfmt and Biome cut their file and then write it: where the disk is full between the two, the empty copy is no layout.
@Test(arguments: [("java", "kt"), ("biome", "css")])
func aCopyThatItsFormatterRefusesIsNotWrittenBack(program: String, suffix: String) throws {
  #if !os(Linux)
    if program == "java" { return }
  #endif
  let script =
    program == "java"
    ? """
    for word; do case $word in
      *a.kt) echo 'fun a() = 1' >"$word"; echo "Done formatting $word" ;;
      *b.kt) : >"$word"; echo "$word (No space left on device)" ;;
    esac; done
    exit 1
    """
    : """
    echo 'fun a() = 1' >a.css; : >b.css
    echo '{"diagnostics": [{"message": "No space left", "location": {"path": "b.css"}}]}' >"$report"
    exit 1
    """
  let (left, ended) = try format(
    ["a.\(suffix)": "a\n", "b.\(suffix)": "b\n"], by: [program: script]
  ) { (try texts(["a.\(suffix)", "b.\(suffix)"], in: $0), $1) }
  #expect(left == ["fun a() = 1\n", "b\n"], "\(ended.log)")
  #expect(ended.end == .exited(1), "\(ended.log)")
  #expect(ended.log.contains("No space left"), "\(ended.log)")
}

/// By the tools themselves: what one says of a file names it as it stands in the repository, and the file beside it is laid
/// out.
@Test(arguments: [
  ("swift", "let  a = 1\n", "let a = 1\n", "let b = (\n", "src/b.swift:1:"),
  ("css", "a{}\n", "a {\n}\n", "b {\n", "src/b.css:"),
  ("py", "a  = 1\n", "a = 1\n", "def b(:\n", "src/b.py:1:"),
  ("sh", "echo  a\n", "echo a\n", "if b\n", "src/b.sh:"),
  ("kt", "fun a()  = 1\n", "fun a() = 1\n", "fun b( {\n", "src/b.kt:1:"),
])
func aFileThatDoesNotParseIsNamedByItsPathAndNotByItsCopys(
  suffix: String, before: String, laidOut: String, broken: String, named: String
) throws {
  #if !os(Linux)
    if suffix == "kt" { return }
  #endif
  let names = ["src/a.\(suffix)", "src/b.\(suffix)"]
  let gate = describedGate(describedStep("unit", "true"))
  try inRepository([names[0]: before, names[1]: broken, "one-gate.json": gate]) { folder in
    let ended = try oneGate("format", in: folder)
    #expect(ended.end == .exited(1), "\(ended.log)")
    #expect(try texts(names, in: folder) == [laidOut, broken], "\(ended.log)")
    let line = ended.log.split(separator: "\n").first {
      $0.contains(named) && !$0.contains("changed during")
    }
    let said = try #require(line, "\(ended.log)")
    #expect(!said.contains("/\(named)"), "\(ended.log)")
    #expect(!said.contains("./"), "\(ended.log)")
  }
}

/// What a formatter is given and makes of it, which every check of the standard passes then.
struct Layout: CustomTestStringConvertible, Sendable {
  let suffix: String
  let before: String
  let laidOut: String
  /// What the files of its language are held to, its formatter's look among it.
  let look: @Sendable (_ files: [String], _ repository: String) throws -> Void

  var testDescription: String { suffix }

  static let all: [Self] = {
    let every = [
      Self(suffix: "swift", before: "let  a = 1\n", laidOut: "let a = 1\n") {
        try refuseWhatSwiftFormatReports($0, repository: $1)
      },
      Self(suffix: "css", before: "a{color:red}\n", laidOut: "a {\n  color: red;\n}\n") {
        try refuseTypeScriptAndCSSOffTheStandard(repository: $1, frozen: [])
      },
      Self(suffix: "js", before: "export const a  = 1\n", laidOut: "export const a = 1;\n") {
        try refuseTypeScriptAndCSSOffTheStandard(repository: $1, frozen: [])
      },
      Self(suffix: "py", before: "print( 1 )\n", laidOut: "print(1)\n") {
        try refuseWhatRuffReports($0, repository: $1)
      },
      Self(
        suffix: "sh", before: "#!/bin/sh\nset -eu\necho  a\n",
        laidOut: "#!/bin/sh\nset -eu\necho a\n"
      ) { try refuseShellOffTheStandard(repository: $1, frozen: []) },
    ]
    #if os(Linux)
      return every + [
        Self(suffix: "kt", before: "fun a()  = 1\n", laidOut: "fun a() = 1\n") {
          try refuseKotlinOffTheStandard(repository: $1, frozen: [])
        }
      ]
    #else
      return every
    #endif
  }()
}

/// A name may be taken for an option, a pattern or two lines. ktfmt alone cannot be asked of the last, as it tells what it
/// did of a file by a line that holds the name: such a file is refused by its name, and the others are laid out.
@Test(arguments: Layout.all)
func aFileOfAnyNameIsLookedAtAndLaidOut(layout: Layout) throws {
  let twoLines = "l\nf.\(layout.suffix)"
  let names = ["-A", "a b", "[x]"].map { "\($0).\(layout.suffix)" } + [twoLines]
  try inRepository(Dictionary(uniqueKeysWithValues: names.map { ($0, layout.before) })) { folder in
    let refused = try #require(throws: Refused.self) { try layout.look(names, folder) }
    for name in names where layout.suffix != "kt" || name != twoLines {
      #expect(refused.description.contains(name), "\(refused)")
    }
    #expect(!refused.description.contains("./"), "\(refused)")
    if layout.suffix == "kt" {
      let says = #""l\nf.kt": ktfmt is not given a file whose name holds a line feed"#
      #expect(refused.description.contains(says), "\(refused)")
      let left = try #require(throws: Refused.self) {
        try rewriteToTheStandard(repository: folder)
      }
      #expect(left.description.contains(says), "\(left)")
      let asItWas = names.map { $0 == twoLines ? layout.before : layout.laidOut }
      #expect(try texts(names, in: folder) == asItWas)
    } else {
      #expect(try rewriteToTheStandard(repository: folder) == names.sorted())
      #expect(try texts(names, in: folder) == names.map { _ in layout.laidOut })
      #expect(throws: Never.self) { try layout.look(names, folder) }
    }
  }
}

/// The system starts no command whose words are longer than its bound, which on Linux is a quarter of the stack's, and
/// says so with no file named. The files are given in portions then, each for a command of its own.
@Test(arguments: Layout.all)
func moreFilesThanOneCommandTakesAreLookedAtAndLaidOut(layout: Layout) throws {
  let long = String(repeating: "x", count: 200)
  let names = (100..<800).map { "\(long)/\(long)/f\($0).\(layout.suffix)" }
  let gate = describedGate(describedStep("unit", "true"))
  var files = Dictionary(uniqueKeysWithValues: names.map { ($0, layout.before) })
  files["src/a"] = ""
  files["one-gate.json"] = gate
  try inRepository(files) { folder in
    // a quarter of it is 256 kB, and the names alone are longer
    let bound = "ulimit -Ss 1024"
    let checked = try oneGate("standard", in: folder, first: bound)
    for name in [names.first, names.last].compactMap(\.self) {
      #expect(checked.log.contains(name), "\(checked.log.prefix(2000))")
    }
    #expect(
      checked.log.contains("one-gate format rewrites"),
      "\(checked.log.suffix(2000))")
    let ended = try oneGate("format", in: folder, first: bound)
    #expect(ended.end == .exited(0), "\(ended.log.prefix(2000))")
    let notLaidOut = try names.filter {
      try String(contentsOfFile: "\(folder)/\($0)", encoding: .utf8) != layout.laidOut
    }
    #expect(notLaidOut.count == 0)
    let passed = try oneGate("standard", in: folder, first: bound)
    #expect(passed.end == .exited(0), "\(passed.log.prefix(2000))")
  }
}

/// ktfmt reads such a file with another character in the place of each byte it cannot read, and would write that.
@Test func aKotlinFileThatIsNoUTF8IsRefusedByItsNameAndTheOthersAreLaidOut() throws {
  #if os(Linux)
    let bytes = Data("// caf".utf8) + [0xe9] + Data("\nfun a()  = 1\n".utf8)
    try inRepository(["b.kt": "fun b()  = 1\n"]) { folder in
      try bytes.write(to: URL(fileURLWithPath: "\(folder)/a.kt"))
      let says = "a.kt: ktfmt is not given a file that is no text in UTF-8"
      let checked = try #require(throws: Refused.self) {
        try refuseKotlinOffTheStandard(repository: folder, frozen: [])
      }
      #expect(checked.description.contains(says), "\(checked)")
      #expect(checked.description.contains("\nb.kt\nktfmt would change"), "\(checked)")
      let refused = try #require(throws: Refused.self) {
        try rewriteToTheStandard(repository: folder)
      }
      #expect(refused.description.contains(says), "\(refused)")
      #expect(try Data(contentsOf: URL(fileURLWithPath: "\(folder)/a.kt")) == bytes)
      #expect(try texts(["b.kt"], in: folder) == ["fun b() = 1\n"])
    }
  #endif
}

/// Biome tells of its bytes as of a file it could not open, which would leave every file as it is.
@Test func aStylesheetThatIsNoUTF8LeavesTheOthersLaidOut() throws {
  let bytes = Data("/* caf".utf8) + [0xe9] + Data(" */\n".utf8)
  try inRepository(["b.css": "a{color:red}\n", "c.js": "f( 1 )\n"]) { folder in
    try bytes.write(to: URL(fileURLWithPath: "\(folder)/a.css"))
    let refused = try #require(throws: Refused.self) {
      try rewriteToTheStandard(repository: folder)
    }
    #expect(
      refused.description
        == "a.css:0: stream did not contain valid UTF-8 [fs/io]\nBiome cannot lay out the files above: mend them"
    )
    #expect(try Data(contentsOf: URL(fileURLWithPath: "\(folder)/a.css")) == bytes)
    let left = try texts(["b.css", "c.js"], in: folder)
    #expect(left == ["a {\n  color: red;\n}\n", "f(1);\n"])
  }
}

/// ruff takes for the repository's own each module that stands there, a folder of no Python and a module that git ignores
/// among them: the imports are sorted as `one-gate test` wants them, by the repository and not by the files laid out.
@Test func importsAreSortedByWhatStandsInTheRepository() throws {
  try inRepository([
    "a.py":
      "import sys\nimport requests\nimport nopython\nimport ignored\n\nprint(sys, requests, nopython, ignored)\n",
    "nopython/a.txt": "", ".gitignore": "ignored.py\n",
  ]) { folder in
    try write(["ignored.py": "A = 1\n"], in: folder)
    try layOutPython(["a.py"], repository: folder)
    let left = try String(contentsOfFile: "\(folder)/a.py", encoding: .utf8)
    #expect(
      left
        == "import sys\n\nimport requests\n\nimport ignored\nimport nopython\n\nprint(sys, requests, nopython, ignored)\n"
    )
    #expect(throws: Never.self) { try refuseWhatRuffReports(["a.py"], repository: folder) }
  }
}

/// ruff has no fix for imports that share a line with another statement, and one-gate test refuses them. Such a block
/// leaves the others sorted, and the file is laid out, by which the next run can sort that block too.
@Test func importsThatRuffCannotSortAreToldAndSortedByTheNextRun() throws {
  let inAFunction =
    "import sys\nimport os\n\nprint(os, sys)\n\n\ndef f() -> None:\n    import b; import a; x = 1\n    print(a, b, x)\n"
  let files = [
    "a.py": inAFunction, "b.py": "x = 1; import os, abc\n\nprint(x, os, abc)\n",
    "c.py": "print( 1 )\n",
  ]
  try inRepository(files) { folder in
    let refused = try #require(throws: Refused.self) {
      try layOutPython(files.keys.sorted(), repository: folder)
    }.description
    #expect(
      refused.hasPrefix("a.py\nb.py\nruff found imports in each file above that are not sorted"),
      "\(refused)")
    let left = try texts(["a.py", "b.py", "c.py"], in: folder)
    #expect(left[0]?.hasPrefix("import os\nimport sys\n") == true, "\(left)")
    #expect(left[1] == "x = 1\nimport os, abc\n\nprint(x, os, abc)\n")
    #expect(left[2] == "print(1)\n")
    try layOutPython(files.keys.sorted(), repository: folder)
    #expect(
      try texts(["b.py"], in: folder)
        == ["x = 1\nimport abc\nimport os\n\nprint(x, os, abc)\n"])
    let sorted = try #require(try texts(["a.py"], in: folder)[0])
    #expect(sorted.contains("    import a\n    import b\n"), "\(sorted)")
  }
}

/// What a stand-in for ruff answers as it is asked which files' imports are to be sorted: each of `files`, by its whole
/// path.
private func toBeSorted(_ files: [String]) -> String {
  let findings = files.map {
    #"{"filename": "'"$repository/\#($0)"'", "location": {"row": 1}, "code": "I001", "message": "", "fix": {}}"#
  }
  return """
    case "$*" in *--output-format=json*) cd "$repository"; repository=$(pwd -P); echo '[\(findings.joined(separator: ","))]'; exit \(files.isEmpty ? 0 : 1) ;; esac
    """
}

/// ruff keeps a last line with no end until it exits, and exits with 0 though it could not write it: where the disk was
/// full, what it printed lacks that line, or holds nothing. The stand-in loses such a line always.
@Test func aLastLineWithNoEndIsNotLostWhereRuffLosesIt() throws {
  let (left, ended) = try format(
    ["a.py": "x = 1\ny = 2", "b.py": "x = 1"],
    by: [
      "ruff": """
      \(toBeSorted(["a.py", "b.py"]))
      case "$*" in check*) perl -0777 -ne 's/[^\\n]+\\z//; print' ;; esac
      """
    ]
  ) { (try texts(["a.py", "b.py"], in: $0), $1) }
  #expect(left == ["x = 1\ny = 2\n", "x = 1\n"], "\(ended.log)")
  #expect(ended.end == .exited(0), "\(ended.log)")
}

/// ruff is asked once which files are to be sorted, and lays all out in one run: a process for each file is time that
/// grows with the repository.
@Test func pythonIsLaidOutByNoProcessForEachFile() throws {
  let names = (100..<200).map { "f\($0).py" }
  let (left, runs) = try format(
    Dictionary(uniqueKeysWithValues: names.map { ($0, "a\n") }),
    by: [
      "ruff": """
      echo "$1" >>"$repository/.git/runs"
      \(toBeSorted(["f150.py"]))
      case "$1" in check) sed 's/a/sorted/' ;; *) for word; do case $word in *.py) echo b >>"$word" ;; esac; done ;; esac
      """
    ]
  ) { folder, ended in
    #expect(ended.end == .exited(0), "\(ended.log)")
    return (try texts(names, in: folder), try texts([".git/runs"], in: folder))
  }
  #expect(left == names.map { $0 == "f150.py" ? "sorted\nb\n" : "a\nb\n" })
  #expect(runs == ["check\ncheck\nformat\n"])
}

/// A file that ruff cannot parse, or that is no text it can read, is refused alone, wherever it stands among the others:
/// their imports are sorted and they are laid out.
@Test func aPythonFileThatRuffCannotReadLeavesTheOthersSortedAndLaidOut() throws {
  let source = "import sys\nimport os\n\nprint( os, sys )\n"
  let laidOut = "import os\nimport sys\n\nprint(os, sys)\n"
  let bytes = Data("# caf".utf8) + [0xe9, 0x0a]
  try inRepository(["a.py": source, "b.py": "def b(:\n", "src/b.py": source]) { folder in
    try bytes.write(to: URL(fileURLWithPath: "\(folder)/c.py"))
    let refused = try #require(throws: Refused.self) {
      try rewriteToTheStandard(repository: folder)
    }.description
    #expect(refused.contains("Failed to parse b.py:1:"), "\(refused)")
    #expect(refused.contains("Failed to read c.py: "), "\(refused)")
    #expect(!refused.contains("a.py"), "\(refused)")
    #expect(
      try texts(["a.py", "b.py", "src/b.py"], in: folder) == [laidOut, "def b(:\n", laidOut])
    #expect(try Data(contentsOf: URL(fileURLWithPath: "\(folder)/c.py")) == bytes)
  }
}

/// ruff may be told to colour what it says, and a script's name may go on as another's error does: neither keeps the other
/// files from their layout, and the script is left out and named, as whether ruff laid it out is not told.
@Test func whatRuffSaysOfOneFileIsNotTakenForAllOfThem() throws {
  let python = "#!/usr/bin/env python3\n"
  try inRepository([
    "tool": "\(python)# a\ndef b(:\n", "tool:3": "\(python)x  = 1\n", "a.py": "x  = 1\n",
    "src/a": "", "one-gate.json": describedGate(describedStep("unit", "true")),
  ]) { folder in
    let ended = try oneGate("format", in: folder, environment: ["FORCE_COLOR": "1"])
    #expect(ended.end == .exited(1), "\(ended.log)")
    #expect(ended.log.contains("Failed to parse tool:3:"), "\(ended.log)")
    #expect(ended.log.contains("ruff laid out the other files"), "\(ended.log)")
    let says =
      "tool, tool:3: what ruff says above fits each of these files, so none of them was laid out"
    #expect(ended.log.contains(says), "\(ended.log)")
    #expect(
      try texts(["a.py", "tool:3"], in: folder) == ["x = 1\n", "\(python)x  = 1\n"],
      "\(ended.log)")
  }
}

/// ruff names every file whose copy it did not lay out. Where it fails and says something else, any may be cut short.
@Test func aRuffThatFailsAndNamesNoFileLeavesEachAsItWas() throws {
  let (left, ended) = try format(
    ["a.py": "a\n", "b.py": "b\n"],
    by: [
      "ruff": """
      \(toBeSorted([]))
      for word; do case $word in *.py) printf half >"$word" ;; esac; done
      echo 'error: Failed to parse a.py:1:1: no' >&2; echo 'error: something else' >&2; exit 2
      """
    ]
  ) { (try texts(["a.py", "b.py"], in: $0), $1) }
  #expect(left == ["a\n", "b\n"], "\(ended.log)")
  #expect(ended.end == .exited(1), "\(ended.log)")
  #expect(ended.log.contains("something else"), "\(ended.log)")
  #expect(ended.log.contains("no Python file was laid out"), "\(ended.log)")
}

/// It ends with 2 where it fails itself: a layout of imports not sorted would say nothing of that.
@Test func aRuffThatFailsToSortTheImportsIsToldAndTheFileLeft() throws {
  let (left, ended) = try format(
    ["a.py": "a\n", "b.py": "b\n"],
    by: [
      "ruff": """
      \(toBeSorted(["a.py", "b.py"]))
      case "$*" in check*b.py*) echo "ruff failed: No space left" >&2; exit 2 ;; check*) cat; echo '# sorted'; exit ;; esac
      for word; do case $word in *.py) echo '# laid out' >>"$word" ;; esac; done
      """
    ]
  ) { (try texts(["a.py", "b.py"], in: $0), $1) }
  #expect(left == ["a\n# sorted\n# laid out\n", "b\n"])
  #expect(ended.end == .exited(1), "\(ended.log)")
  #expect(ended.log.contains("ruff failed: No space left"), "\(ended.log)")
  #expect(ended.log.contains("ruff on b.py ended with "), "\(ended.log)")
}

/// swift-format leaves out what a `.swift-format-ignore` names, and looks for one in every folder above a file. One above
/// the repository would have `one-gate test` pass what is not laid out, and one above the copies would keep `one-gate
/// format` from laying anything out, each with no word: swift-format is not begun, and the other languages are laid out.
@Test(arguments: ["repository", "copies"])
func anIgnoreFileAboveTheRepositoryOrTheCopiesIsRefused(above: String) throws {
  let gate = describedGate(describedStep("unit", "true"))
  let source = "let  a = 1\n"
  let files = ["a.swift": source, "b.sh": "echo  b\n", "src/a": "", "one-gate.json": gate]
  // neither folder is below the other, so that the file above the one is above it alone
  try inFolder { copies in
    try inRepository(files) { folder in
      let ignoring = above == "copies" ? copies : "\(folder)/.."
      try write([".swift-format-ignore": "*\n"], in: ignoring)
      let environment = ["TMPDIR": copies]
      let says =
        "\(try realPath(ignoring))/.swift-format-ignore: swift-format leaves out what this file names, as it looks for one "
        + "in every folder above a file: remove it, "
      let ended = try oneGate("format", in: folder, environment: environment)
      #expect(ended.end == .exited(1), "\(ended.log)")
      #expect(ended.log.contains(says), "\(ended.log)")
      #expect(try texts(["a.swift", "b.sh"], in: folder) == [source, "echo b\n"])
      let checked = try oneGate("standard", in: folder, environment: environment)
      #expect(checked.end == .exited(1), "\(checked.log)")
      // no copy is made for its look
      #expect(
        checked.log.contains(says) == (above == "repository"),
        "\(checked.log)")
      #expect(
        checked.log.contains("a.swift:1:") == (above == "copies"),
        "\(checked.log)")
    }
  }
}

/// swift-format never ends on a copy whose path goes through `..`, and ktfmt names one whose path holds `//` by another path
/// than it was given. One of the folders is a link, after which `..` is not the folder the path was written in.
@Test func theTemporaryFolderMayBeWrittenThroughAnother() throws {
  var files = ["a.swift": "let  a = 1\n"]
  var laidOut = ["let a = 1\n"]
  #if os(Linux)
    files["b.kt"] = "fun b()  = 1\n"
    laidOut.append("fun b() = 1\n")
  #endif
  let gate = describedGate(describedStep("unit", "true"))
  try inRepository(files.merging(["src/a": "", "one-gate.json": gate]) { $1 }) { folder in
    let beside = "\(folder)/../beside"
    for made in ["\(beside)/real/in", "\(beside)/real/temporary"] {
      try FileManager.default.createDirectory(atPath: made, withIntermediateDirectories: true)
    }
    try FileManager.default.createSymbolicLink(
      atPath: "\(beside)/link", withDestinationPath: "real/in")
    // a net for a swift-format that never ends, and no measure of a run that may first fetch ktfmt on a busy machine
    let ended = try oneGate(
      "format", in: folder, environment: ["TMPDIR": "\(beside)//link/../temporary"],
      stoppingAfter: .seconds(600))
    #expect(ended.end == .exited(0), "\(ended.log)")
    #expect(try texts(files.keys.sorted(), in: folder) == laidOut, "\(ended.log)")
    // the folder of the files that tell what runs there are, with none in it
    let left = try FileManager.default.subpathsOfDirectory(atPath: "\(beside)/real/temporary")
    #expect(left.allSatisfy { $0.wholeMatch(of: /one-gate-runs[-0-9]*/) != nil }, "\(left)")
  }
}

/// The text of a file that its owner alone may read is never open to others, whenever the run is killed.
@Test func aNewFileIsItsOwnersAloneUntilItHasTheModeOfTheOld() throws {
  let mode = try inFolder { folder in
    try makeFile("\(folder)/new", holding: Data("a".utf8))
    return try FileManager.default.attributesOfItem(atPath: "\(folder)/new")[.posixPermissions]
      as? Int
  }
  #expect(mode == 0o600)
}

// MARK: a file written whole or not at all

/// Files that end up longer than a shell's bound on what one program writes, which ends the write in its middle: by a
/// signal, as a kill does, and where the signal is ignored by an error of the system's, as a full disk does. The bound
/// counts blocks, of 512 bytes in Debian's sh and of 1024 in macOS's, and the files are longer than it is by either.
private let boundOfAFile = "ulimit -Sf 128"
private let long = 200_000

/// What is wrong once `one-gate format`, which wrote `file` of `folder`, was cut short by `bound` and `ended`: the file
/// holds what it held, and the new file that a kill leaves beside it is cleared by the next run, which lays the file out.
private func wrong(
  with file: String, in folder: String, holding before: String, by bound: String,
  _ ended: (end: End, log: String), environment: [String: String]
) throws -> [String] {
  var wrong: [String] = []
  func want(_ holds: Bool, _ what: @autoclosure () throws -> String) rethrows {
    if !holds { wrong.append(try what()) }
  }
  let beside = try newFilesLeft(in: folder)
  let left = try String(contentsOfFile: "\(folder)/\(file)", encoding: .utf8)
  want(left == before, "it holds \(left.utf8.count) of \(before.utf8.count) bytes")
  if bound == boundOfAFile {
    want(ended.end == .signaled(SIGXFSZ), "it ended with \(ended.end): \(ended.log)")
    want(beside.count == 1, "beside it stand \(beside)")
  } else {
    let said = "\(file) cannot be written: File too large: mend that"
    want(
      ended.end == .exited(1) && ended.log.contains(said),
      "\(ended.end): \(ended.log)")
    want(beside == [], "beside it stand \(beside)")
  }
  let next = try oneGate("format", in: folder, environment: environment)
  want(next.end == .exited(0), "the next run ended with \(next.end): \(next.log)")
  for name in beside {
    want(
      next.log.contains("gate: removed \(name), "),
      "the next run said \(next.log)")
  }
  let after = try newFilesLeft(in: folder)
  want(after == [], "the next run left \(after)")
  want(
    try String(contentsOfFile: "\(folder)/\(file)", encoding: .utf8) != before,
    "the next run did not lay it out: \(next.log)")
  return wrong
}

/// What stands in a file cut short in the middle of its write is lost where no commit holds it.
@Test(arguments: [boundOfAFile, "trap '' XFSZ && \(boundOfAFile)"])
func aStylesheetWhoseWriteIsCutShortIsLeftWhole(bound: String) throws {
  let script = """
    ulimit -Sf unlimited
    head -c \(long) /dev/zero | tr '\\0' '\\n' >>a.css
    """
  let wrong = try format(
    ["a.css": "a{}\n"], by: ["biome": script], first: bound,
    adding: ["PATH": try pathWithGitItself()]
  ) {
    try wrong(
      with: "a.css", in: $0, holding: "a{}\n", by: bound, $1,
      environment: try standingIn(["biome": script], for: $0))
  }
  #expect(wrong == [])
}

@Test(arguments: [boundOfAFile, "trap '' XFSZ && \(boundOfAFile)"])
func aDescriptionWhoseWriteIsCutShortIsLeftWhole(bound: String) throws {
  let comment = String(repeating: "a", count: long)
  let description = describedGate(describedStep("unit", "true # \(comment)")) + "\n"
  let wrong = try inRepository(["src/a": "", "one-gate.json": description]) { folder in
    try wrong(
      with: "one-gate.json", in: folder, holding: description, by: bound,
      try oneGate(
        "format", in: folder, environment: ["PATH": try pathWithGitItself()], first: bound),
      environment: [:])
  }
  #expect(wrong == [])
}

/// Whatever is done before the look is time in which a save is lost: by then the new file is whole, with the mode of the
/// one whose place it takes, and nothing is left to do but that.
@Test func theLookAtAFileIsTheLastBeforeANewOneTakesItsPlace() throws {
  try inRepository(["a.sh": "a"]) { folder in
    let place = "\(folder)/a.sh"
    try FileManager.default.setAttributes([.posixPermissions: 0o750], ofItemAtPath: place)
    var looks = 0
    try writeWhole(Data("whole".utf8), as: "a.sh", in: folder, while: "the test") { now in
      looks += 1
      #expect(now == Data("a".utf8))
      let new = try newFilesLeft(in: folder)
      #expect(new.count == 1)
      let beside = "\(folder)/\(new.first ?? "")"
      #expect(try String(contentsOfFile: beside, encoding: .utf8) == "whole")
      let mode = try FileManager.default.attributesOfItem(atPath: beside)[.posixPermissions]
      #expect(mode as? Int == 0o750)
      return true
    }
    #expect(looks == 1)
    #expect(try texts(["a.sh"], in: folder) == ["whole"])
    #expect(try newFilesLeft(in: folder) == [])
  }
}

#if os(Linux)
  /// No new file takes the place of a file that is a mount, as a container has them, and written in place it could be cut
  /// short.
  @Test(.makesAMount)
  func aFileWhoseMountRefusesTheRenameIsLeftAndToldInTheSystemsWords() throws {
    let description = describedGate(describedStep("unit", "true")) + "\n"
    try inRepository(["src/a": "", "one-gate.json": description]) { folder in
      let ended = try attemptInOneLog(
        [
          "unshare", "--user", "--map-root-user", "--mount", "sh", "-c",
          "mount --bind one-gate.json one-gate.json && exec env \"$@\"", "sh",
        ] + onThisMachine() + ["\(try folderOfOneGate())/one-gate", "format"], in: folder)
      #expect(ended.end == .exited(1), "\(ended.log)")
      #expect(
        ended.log.contains("one-gate.json cannot be written: Device or resource busy: "),
        "\(ended.log)")
      #expect(try texts(["one-gate.json"], in: folder) == [description])
      #expect(try newFilesLeft(in: folder) == [])
    }
  }
#endif

/// A script stays one that can be run, and a link the link it is.
@Test func aFileWrittenAnewKeepsItsModeAndALinkIsLeftALink() throws {
  let description = describedGate(describedStep("unit", "true"))
  try format(
    ["a.css": "a{}\n", "b.css": "b{}\n", "gate/described.json": "\(description)\n"],
    by: ["biome": "for file in a b; do echo \"$file {}\" >$file.css; done"],
    first: """
      chmod 750 a.css && chmod 440 b.css && chmod 600 gate/described.json &&
      ln -sf gate/described.json one-gate.json
      """
  ) { folder, ended in
    #expect(ended.end == .exited(0), "\(ended.log)")
    let files = ["a.css", "b.css", "gate/described.json"]
    let left = try texts(files, in: folder)
    #expect(left == ["a {}\n", "b {}\n", description])
    let modes = try files.map {
      try FileManager.default.attributesOfItem(atPath: "\(folder)/\($0)")[.posixPermissions] as? Int
    }
    #expect(modes == [0o750, 0o440, 0o600])
    let link = try? FileManager.default.destinationOfSymbolicLink(
      atPath: "\(folder)/one-gate.json")
    #expect(link == "gate/described.json")
  }
}

/// Nothing else would tell that this file is not laid out.
@Test func aCopyThatBiomeTookAwayIsToldAndItsFileLeft() throws {
  let (left, ended) = try format(
    ["a.css": "a{}\n", "b.css": "b{}\n"], by: ["biome": "rm a.css; echo 'b {}' >b.css"]
  ) { (try texts(["a.css", "b.css"], in: $0), $1) }
  #expect(left == ["a{}\n", "b {}\n"])
  #expect(ended.end == .exited(1), "\(ended.log)")
  #expect(
    ended.log.contains(
      "a.css: its copy, which Biome laid out, was not read back, as the system answered No such file"
    ),
    "\(ended.log)")
}

// MARK: what a run that was killed left

/// The name of a new file as `writeWhole` gives it.
private func aNewFile(_ digit: Int) -> String {
  "\(beginningOfANewFile)00000000-0000-0000-0000-00000000000\(digit)"
}

/// A writer's own file or folder may begin as OneGate's do.
@Test func whatOnlyBeginsAsANewFileIsNotRemoved() throws {
  let description = describedGate(describedStep("unit", "true"))
  let kept = ["\(beginningOfANewFile)notes.md", "\(aNewFile(1))/a.txt"]
  try inRepository(["src/a": "", "one-gate.json": description]) { folder in
    try write([kept[0]: "mine", kept[1]: "mine"], in: folder)
    let ended = try oneGate("format", in: folder)
    #expect(ended.end == .exited(0), "\(ended.log)")
    #expect(!ended.log.contains("removed"), "\(ended.log)")
    #expect(try texts(kept, in: folder) == ["mine", "mine"])
  }
}

/// Beside a file in a folder git reads, and where git ignores it, as no commit would show it then.
@Test(arguments: ["", ".*\n"])
func whatAKilledRunLeftIsRemovedAndSaid(ignored: String) throws {
  let description = describedGate(describedStep("unit", "true"))
  let left = [aNewFile(1), "src/\(aNewFile(2))"]
  try inRepository(["src/a": "", "one-gate.json": description, "ignored": ignored]) { folder in
    try write([left[0]: "half", left[1]: "half", ".gitignore": ignored], in: folder)
    let ended = try oneGate("format", in: folder)
    #expect(ended.end == .exited(0), "\(ended.log)")
    #expect(try texts(left, in: folder) == [nil, nil])
    for name in left {
      #expect(
        ended.log.contains(
          "gate: removed \(name), which a run of one-gate format that was killed left as it wrote it"
        ),
        "\(ended.log)")
    }
  }
}

/// The move ends with git add -A, which would commit it.
@Test func theMoveRemovesWhatAKilledRunLeft() throws {
  let description = describedGate(describedStep("unit", "true"))
  let left = "src/\(aNewFile(1))"
  try inRepository(["src/a": "", "onegate.json": description]) { folder in
    try write([left: "onegate"], in: folder)
    let ended = try oneGate("format", in: folder)
    #expect(ended.end == .exited(0), "\(ended.log)")
    #expect(ended.log.contains("gate: removed \(left), "), "\(ended.log)")
    #expect(!ended.log.contains("\(left): one-gate written"), "\(ended.log)")
    #expect(try texts([left, "one-gate.json"], in: folder) == [nil, description])
  }
}

/// Two runs in one clone take nothing from each other: the second runs while the first one's formatter does.
@Test func whatARunStillGoingWritesIsLeftToIt() throws {
  let new = aNewFile(1)
  let script = """
    [ -e "$repository/.git/inner" ] && exit 0
    echo half >"$repository/\(new)"
    (cd "$repository" && one-gate format >.git/inner 2>&1; echo $? >>.git/inner)
    cp "$repository/\(new)" "$repository/.git/left"
    """
  try format(["a.css": "a {}\n"], by: ["biome": script]) { folder, ended in
    #expect(ended.end == .exited(0), "\(ended.log)")
    let inner = try String(contentsOfFile: "\(folder)/.git/inner", encoding: .utf8)
    #expect(inner.hasSuffix("\n0\n"), "\(inner)")
    #expect(!inner.contains("removed"), "\(inner)")
    #expect(
      inner.contains(
        "gate: \(new) is left, as another one-gate format runs in this clone and may be writing it"),
      "\(inner)")
    #expect(try texts([".git/left"], in: folder) == ["half\n"])
    let next = try oneGate(
      "format", in: folder, environment: try standingIn(["biome": ":"], for: folder))
    #expect(next.log.contains("gate: removed \(new), "), "\(next.log)")
  }
}

/// A volume of the network's may lock no folder: nothing tells then whether another run goes on, and the files are laid out
/// all the same.
@Test func whereNoLockIsGivenNothingIsRemovedAndTheWorkIsDone() throws {
  let new = aNewFile(1)
  try inRepository(["src/a": ""]) { folder in
    var said: [Line] = []
    func clearing() throws -> String {
      try clearingWhatAKilledRunLeft(
        in: folder,
        lock: { _, _ in
          errno = EOPNOTSUPP
          return -1
        }, say: { said.append($0) }
      ) { "worked" }
    }
    #expect(try clearing() == "worked")
    // which macOS says in other words than Linux
    let itsWords = systemsWords(of: EOPNOTSUPP)
    let why = "gate: the system gives no lock on the folder \(folder), \(itsWords), "
    #expect(
      said == [
        .passed(
          why
            + "so nothing tells whether another one-gate format runs in it, and what a killed one left there is not "
            + "looked for")
      ])
    said = []
    try write([new: "half"], in: folder)
    #expect(try clearing() == "worked")
    #expect(try texts([new], in: folder) == ["half"])
  }
}

/// One that is committed is no longer format's to remove, and the gate passes no tree with one.
@Test func whatAKilledRunLeftIsRefusedByTheTestWhereGitListsIt() throws {
  let description = describedGate(describedStep("unit", "true"))
  let left = ["src/\(aNewFile(1))", "src/\(aNewFile(2))"]
  try inRepository(["src/a": "", "one-gate.json": description, left[0]: "half"]) { folder in
    try write([left[1]: "half"], in: folder)
    let refused = try oneGate("test", in: folder)
    #expect(refused.end == .exited(1), "\(refused.log)")
    #expect(
      refused.log.contains("rm -- \(left[0]) \(left[1])"), "\(refused.log)")
    let ended = try oneGate("format", in: folder)
    #expect(ended.end == .exited(0), "\(ended.log)")
    #expect(try texts(left, in: folder) == ["half", nil])
    #expect(!ended.log.contains("removed \(left[0])"), "\(ended.log)")
  }
}

// MARK: what the layout leaves to be mended by hand

/// By the tools themselves: whoever runs `one-gate format` alone would else meet each finding in the whole `one-gate test`.
@Test(arguments: [
  (
    "swift", "func f(a: () -> Void, b: () -> Void) {}\nf(a: { }) { }\n",
    "func f(a: () -> Void, b: () -> Void) {}\nf(a: {}) {}\n",
    "src/a.swift:2:1: error: [OnlyOneTrailingClosureArgument]"
  ),
  (
    "py", "def f() -> int:\n    l  = 1\n    return l\n",
    "def f() -> int:\n    l = 1\n    return l\n",
    "src/a.py:2: Ambiguous variable name: `l` [E741]"
  ),
  (
    "sh", "#!/bin/sh\nset -eu\necho  $1\n", "#!/bin/sh\nset -eu\necho $1\n",
    "src/a.sh:3: Double quote to prevent globbing and word splitting. [SC2086]"
  ),
])
func whatNoFormatterMendsIsToldWithItsPlaceAndRuleAndTheFileStaysLaidOut(
  suffix: String, before: String, laidOut: String, finding: String
) throws {
  let file = "src/a.\(suffix)"
  let gate = describedGate(describedStep("unit", "true"))
  try inRepository([file: before, "one-gate.json": gate]) { folder in
    let ended = try oneGate("format", in: folder)
    #expect(ended.end == .exited(1), "\(ended.log)")
    #expect(ended.log.contains(finding), "\(ended.log)")
    #expect(ended.log.hasSuffix("\n\(lastOfAFormat)"), "\(ended.log)")
    #expect(try texts([file], in: folder) == [laidOut])
  }
}

/// Each finds nothing of its own to leave once it laid a file out, but where a second run of it would lay the file out
/// another way, which the standard would refuse.
@Test(arguments: [
  (
    "biome", "css",
    #"echo '{"diagnostics": [{"category": "format", "message": "", "location": "#
      + #"{"path": "a.css", "start": {"line": 1}}}]}' >"$report"; exit 1"#,
    "a.css:1: not laid out as Biome does [format]"
  ),
  ("shfmt", "sh", "echo a.sh", "a.sh\nshfmt would change the files above"),
])
func aFormatterThatWouldChangeItsOwnLayoutIsTold(
  program: String, suffix: String, asALinter: String, finding: String
) throws {
  let ended = try format(
    ["a.\(suffix)": "\n"], by: [program: ":"], asLinters: [program: asALinter]
  ) { $1 }
  #expect(ended.end == .exited(1), "\(ended.log)")
  #expect(ended.log.contains(finding), "\(ended.log)")
}

/// The linter of a language whose layout is refused would say the same of the same files once more; the others are asked.
@Test func aLayoutThatIsRefusedLeavesTheLintersOfTheOtherLanguagesAsked() throws {
  let gate = describedGate(describedStep("unit", "true"))
  try inRepository([
    "src/a.py": "l = 1\n", "src/b.swift": "let b = (\n", "one-gate.json": gate,
  ]) { folder in
    let text = try oneGate("format", in: folder).log
    #expect(text.contains("src/a.py:1: Ambiguous variable name: `l` [E741]"), "\(text)")
    let says =
      "gate: not asked what the layout leaves to be mended by hand, as the layout before it was refused: swift-format's "
      + "linter: run one-gate format again once that is mended\n"
    #expect(text.contains(says), "\(text)")
  }
}

// MARK: what a run did

/// Another may save a file once it is laid out, so a run that passes does not say of the files it names how they are laid
/// out.
@Test func aRunThatPassesNamesWhatChangedAsOneThatIsRefusedDoes() throws {
  let ended = try format(["a.css": "a{}\n"], by: ["biome": "echo 'a {}' >a.css"]) { $1 }
  #expect(ended.end == .exited(0), "\(ended.log)")
  #expect(
    ended.log
      == "gate: changed during this run, by the layout or by another's save: a.css\n\(lastOfAFormat)"
  )
}

/// The files of the other languages are laid out then, which nothing else of the run says.
@Test func aRunThatRefusesAFileNamesFirstThoseItChanged() throws {
  let ended = try format(
    ["a.css": "a{}\n", "b.css": "b {}\n", "c.swift": "let c = (\n"],
    by: ["biome": "echo 'a {}' >a.css"]
  ) { $1 }
  #expect(ended.end == .exited(1), "\(ended.log)")
  let said = ended.log.split(separator: "\n").map(String.init)
  #expect(
    said.first == "gate: changed during this run, by the layout or by another's save: a.css",
    "\(ended.log)")
  #expect(ended.log.contains("c.swift:"), "\(ended.log)")
}

/// A Swift file that is gone, or that may not be read, as the run comes to read it. git, which is asked of its attributes
/// once it is listed, takes it away then.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a file whatever its rights, so none is refused: run this test as another user"),
  arguments: [
    ("rm -f", "b.swift was taken away before swift-format read it, so swift-format read none"),
    ("chmod 0", "/b.swift was not read, as the system answered Permission denied: "),
  ])
func aSwiftFileThatIsNotReadLeavesTheOtherLanguagesLaidOut(command: String, says: String) throws {
  let git = """
    PATH=${PATH#*:} git "$@" || exit
    case "$*" in *check-attr*b.swift*) [ ! -e "$repository/b.swift" ] || \(command) "$repository/b.swift" ;; esac
    """
  try format(
    ["a.css": "a{}\n", "b.swift": "let b = 1\n"],
    by: ["biome": "echo 'a {}' >a.css", "git": git]
  ) { folder, ended in
    if command != "rm -f" {
      try FileManager.default.setAttributes(
        [.posixPermissions: 0o644], ofItemAtPath: "\(folder)/b.swift")
    }
    #expect(ended.end == .exited(1), "\(ended.log)")
    #expect(ended.log.contains(says), "\(ended.log)")
    #expect(try texts(["a.css"], in: folder) == ["a {}\n"], "\(ended.log)")
  }
}

/// Its first line may name a shell or Python, and one that is not asked for its layout is told once the others have theirs. The
/// lists of the shell scripts and of the Python files both ask it.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a file whatever its rights, so none is refused: run this test as another user"))
func aScriptWhoseFirstLineIsNotReadIsToldOnceAndTheOthersAreLaidOut() throws {
  let git = """
    PATH=${PATH#*:} git "$@" || exit
    case "$*" in *check-attr*) chmod 0 "$repository/run" ;; esac
    """
  try format(
    ["a.css": "a{}\n", "b.sh": "#!/bin/sh\n", "run": "#!/bin/sh\necho $1\n"],
    by: ["biome": "echo 'a {}' >a.css", "shfmt": "echo '#!/bin/bash' >b.sh", "git": git]
  ) { folder, ended in
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o644], ofItemAtPath: "\(folder)/run")
    #expect(ended.end == .exited(1), "\(ended.log)")
    let said = "/run was not read, as the system answered Permission denied: "
    #expect(
      ended.log.components(separatedBy: said).count == 2, "\(ended.log)")
    #expect(
      try texts(["a.css", "b.sh"], in: folder) == ["a {}\n", "#!/bin/bash\n"],
      "\(ended.log)")
  }
}

#if os(Linux)
  /// The bytes of every file held to the end would grow with the repository.
  @Test func theFilesLaidOutAreNotHeldInMemory() throws {
    let (count, megabytes) = (64, 2)
    let sheet = String(repeating: "\n", count: megabytes << 20)
    var files = Dictionary(uniqueKeysWithValues: (1...count).map { ("a\($0).css", sheet) })
    files["a.sh"] = "#!/bin/sh\n"
    // shfmt runs once Biome's files are written
    let peak = try format(
      files,
      by: [
        "biome": "for file in *.css; do echo >>\"$file\"; done",
        "shfmt": "grep -E '^(Name|VmHWM):' /proc/$PPID/status >\"$repository/.git/peak\"",
      ]
    ) { folder, ended in
      #expect(ended.end == .exited(0), "\(ended.log)")
      #expect(ended.log.contains(" a\(count).css"), "\(ended.log)")
      return try String(contentsOfFile: "\(folder)/.git/peak", encoding: .utf8)
    }
    let said = peak.split(whereSeparator: \.isWhitespace)
    #expect(said.prefix(2) == ["Name:", "one-gate"], "\(peak)")
    let kilobytes = try #require(said.compactMap { Int($0) }.first, "\(peak)")
    #expect(
      kilobytes < count * megabytes << 10, "\(kilobytes) kB, of files of \(count * megabytes) MB")
  }
#endif
