import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private func fixes(_ line: String, of file: String = "Sources/A/A.swift") -> [String] {
  swiftFindings(in: "\(line)\n", of: file, builtOnMacOS: true)
    .filter { $0.contains("[stop-says-why]") }
    .compactMap { $0.components(separatedBy: "\n  fix: ").last }
}

/// Swift 6.4.3 with -O prints a fatalError's message, and neither precondition's nor preconditionFailure's.
@Test(arguments: [
  ("preconditionFailure(\"x\")", "write fatalError(\"x\"), which one-gate format writes too"),
  (
    "precondition(a > 1, \"x\")",
    "write guard a > 1 else { fatalError(\"x\") }, which one-gate format writes too"
  ),
  (
    "Swift.precondition(a, \"x\")",
    "write guard a else { Swift.fatalError(\"x\") }, which one-gate format writes too"
  ),
  (
    "let b = a ?? { preconditionFailure(\"x\") }()",
    "write fatalError(\"x\"), which one-gate format writes too"
  ),
  ("let b = c ? 1 : preconditionFailure(\"x\")", "write fatalError(\"x\")"),
  (
    "let b: Void = precondition(a, \"x\")",
    "write guard a else { fatalError(\"x\") }, a statement of its own"
  ),
  (
    "let b: Void = if a { precondition(c, \"x\") } else { () }",
    "write guard c else { fatalError(\"x\") }, a statement of its own"
  ),
  (
    "precondition(/* why */ false, \"x\")",
    "write fatalError( /* why */ \"x\"), which one-gate format writes too"
  ),
  (
    "precondition(false, \"\"\"\n  x\n  y\n  \"\"\")",
    "write fatalError(…) of the same arguments, which one-gate format writes too"
  ),
  (
    "precondition(a, \"\"\"\n  x\n  y\n  \"\"\")",
    "write guard … else { fatalError(…) } of the same arguments, which one-gate format writes too"
  ),
  (
    "fatalError()",
    "write fatalError(\"…\") with why the program stops there in place of …, which nothing here says"
  ),
  (
    "fatalError(\"\")",
    "write fatalError(\"…\") with why the program stops there in place of …, which nothing here says"
  ),
  (
    "preconditionFailure()",
    "write fatalError(\"…\") with why the program stops there in place of …, which nothing here says"
  ),
  (
    "precondition(a, file: f, line: l)",
    "write guard a else { fatalError(\"…\", file: f, line: l) } with why the program stops there in place of …, which "
      + "nothing here says"
  ),
])
func aStopIsRefusedWithTheTextThatSaysWhy(line: String, fix: String) {
  let inTestSupport =
    "; where only tests depend on this target, throw an error that says the same, past any catch around it"
  #expect(fixes(line) == [fix + inTestSupport])
}

@Test(arguments: [
  "fatalError(\"x\")", "fatalError(reason)", "Swift.fatalError(\"x\", file: f, line: l)",
  "assert(a)", "assertionFailure(\"x\")", "queue.precondition(a)",
  "dispatchPrecondition(condition: .onQueue(q))",
  // a function of the repository's own
  "precondition()", "precondition(that: a, \"x\")", "fatalError(code: 3)",
  "preconditionFailure(of: a)",
])
func whatSaysWhyOrIsNoStopOfAReleaseBuildStands(line: String) {
  #expect(fixes(line) == [])
}

/// Nor is it a crash of a test.
@Test(arguments: [
  "precondition(that: a, \"x\")", "fatalError(code: 3)", "precondition(true) {}",
  "precondition(a, \"x\") { b }", "fatalError { b }",
])
func aFunctionOfTheRepositorysOwnNamedAsAStopIsNoCrashInATest(line: String) {
  let source = "import Testing\n\(line)\n"
  #expect(swiftFindings(in: source, of: "Tests/ATests/A.swift", builtOnMacOS: true) == [])
}

/// In a test `no-crash-in-tests` refuses each, whatever it says.
@Test(arguments: ["fatalError()", "precondition(a)", "preconditionFailure(\"x\")"])
func noStopIsRefusedByTwoRules(line: String) {
  let inATest = swiftFindings(
    in: "import Testing\n\(line)\n", of: "Tests/ATests/A.swift", builtOnMacOS: true)
  #expect(inATest.count == 1)
  #expect(inATest.first?.contains("[no-crash-in-tests]") == true, "\(inATest)")
  // the body of an exit test is to stop
  #expect(
    swiftFindings(
      in: "import Testing\nawait #expect(processExitsWith: .failure) { \(line) }\n",
      of: "Tests/ATests/A.swift", builtOnMacOS: true) == [])
}

/// Each case stops when the program is given its number.
private let program = #"""
  func why(_ n: Int) -> String { "by a function, \(n)" }
  let reason = "by name"
  let n = Int(CommandLine.arguments[1]) ?? 0
  let list = [n]

  func value(_ n: Int) -> Int {
    switch n {
    case 0: 0
    default: preconditionFailure("in a switch that is a value, \(n)")
    }
  }

  func stop(file: StaticString = #file, line: UInt = #line) {
    precondition(n != 2, "with a place", file: file, line: line)
  }

  precondition(n != 1, "interpolated \(n)")  // of one
  stop()
  precondition(!list.contains { $0 == 3 }, reason)
  precondition(
    // the caller counts
    n != 4,  // never four
    // said to the caller
    "with comments"  // the end
  )
  precondition(
    n != 5,
    """
    of two lines,
      \(n)
    """)
  if n == 6 { preconditionFailure(why(n)) }
  #if os(Linux) || os(macOS)
    precondition(list.allSatisfy { $0 != 7 } && n != 70, "under an #if")
  #else
    preconditionFailure("elsewhere")
  #endif
  precondition(list.filter { $0 == 8 }.isEmpty, "of a chain")
  if n == 9 {
    precondition(false, "whatever")
  }
  _ = [n].map { m in precondition({ m != 10 }(), "in a closure") }
  _ = value(n == 11 ? 11 : 0)
  if n == 12 { Swift.preconditionFailure("of the library") }
  if n == 13 { fatalError("as before") }
  print("ran on")

  """#

@Test func theFormatWritesEachStopAsTheOneThatSaysWhy() throws {
  try inRepository(["Sources/main.swift": program]) { folder in
    let first = try rewriteToTheStandard(repository: folder)
    #expect(first == ["Sources/main.swift"])
    let written = try String(contentsOfFile: "\(folder)/Sources/main.swift", encoding: .utf8)
    #expect(written == programWritten)
    let second = try rewriteToTheStandard(repository: folder)
    #expect(second == [])
    #expect(
      swiftFindings(in: written, of: "Sources/main.swift", builtOnMacOS: true)
        .filter { $0.contains("[stop-says-why]") } == [])
  }
}

private let programWritten = #"""
  func why(_ n: Int) -> String { "by a function, \(n)" }
  let reason = "by name"
  let n = Int(CommandLine.arguments[1]) ?? 0
  let list = [n]

  func value(_ n: Int) -> Int {
    switch n {
    case 0: 0
    default: fatalError("in a switch that is a value, \(n)")
    }
  }

  func stop(file: StaticString = #file, line: UInt = #line) {
    guard n != 2 else { fatalError("with a place", file: file, line: line) }
  }

  guard n != 1 else { fatalError("interpolated \(n)") }  // of one
  stop()
  guard !(list.contains { $0 == 3 }) else { fatalError(reason) }
  guard
    // the caller counts
    n != 4  // never four
  else {
    fatalError(
      // said to the caller
      "with comments"  // the end
    )
  }
  guard n != 5 else {
    fatalError(
      """
      of two lines,
        \(n)
      """)
  }
  if n == 6 { fatalError(why(n)) }
  #if os(Linux) || os(macOS)
    guard (list.allSatisfy { $0 != 7 }) && n != 70 else { fatalError("under an #if") }
  #else
    fatalError("elsewhere")
  #endif
  guard (list.filter { $0 == 8 }).isEmpty else { fatalError("of a chain") }
  if n == 9 {
    fatalError("whatever")
  }
  _ = [n].map { m in guard ({ m != 10 }()) else { fatalError("in a closure") } }
  _ = value(n == 11 ? 11 : 0)
  if n == 12 { Swift.fatalError("of the library") }
  if n == 13 { fatalError("as before") }
  print("ran on")

  """#

@Test(arguments: [
  (
    "precondition(a, \"x\"); precondition(b, \"y\")",
    "guard a else { fatalError(\"x\") }; guard b else { fatalError(\"y\") }"
  ),
  (
    "precondition(list.allSatisfy { precondition($0 > 0, \"x\"); return true }, \"y\")",
    "guard (list.allSatisfy { guard $0 > 0 else { fatalError(\"x\") }; return true }) else { fatalError(\"y\") }"
  ),
  // braces in parentheses or brackets are no block's to a guard
  (
    "precondition(all([1].map { $0 }) && a[{ 1 }()] == 1, \"x\")",
    "guard all([1].map { $0 }) && a[{ 1 }()] == 1 else { fatalError(\"x\") }"
  ),
  ("precondition(a /* b */, \"x\")", "guard a /* b */  else { fatalError(\"x\") }"),
  ("precondition(é, \"字\")", "guard é else { fatalError(\"字\") }"),
  // what is false whatever stands beside it, whose comments stay
  ("precondition(/* why */ false, \"x\")", "fatalError( /* why */ \"x\")"),
  // a guard is no value: such a stop is written where it has a value to give, a fatalError's, or is no value itself
  (
    "let b: Void = if a { precondition(c, \"x\") } else { () }",
    "let b: Void = if a { precondition(c, \"x\") } else { () }"
  ),
  (
    "b = switch a { case 1: precondition(c, \"x\")\ndefault: precondition(false, \"y\") }",
    "b = switch a { case 1: precondition(c, \"x\")\ndefault: fatalError(\"y\") }"
  ),
  (
    "b = if a { () } else if d { if e { precondition(c, \"x\") } else { () } } else { () }",
    "b = if a { () } else if d { if e { precondition(c, \"x\") } else { () } } else { () }"
  ),
  (
    "let b: Void = if a { precondition(c, \"x\"); throw E() } else { () }",
    "let b: Void = if a { guard c else { fatalError(\"x\") }; throw E() } else { () }"
  ),
  (
    "if a { precondition(c, \"x\") } else { () }",
    "if a { guard c else { fatalError(\"x\") } } else { () }"
  ),
  // a function of the repository's own
  ("precondition(that: a, \"x\")", "precondition(that: a, \"x\")"),
  ("preconditionFailure(\"x\", code: 3)", "preconditionFailure(\"x\", code: 3)"),
  ("precondition(a, \"x\", \"y\")", "precondition(a, \"x\", \"y\")"),
  ("precondition(a, \"x\", line: 1, file: f)", "precondition(a, \"x\", line: 1, file: f)"),
  (
    "precondition(a, \"x\", file: f, line: 1)",
    "guard a else { fatalError(\"x\", file: f, line: 1) }"
  ),
  ("precondition(a, \"x\", line: 1)", "guard a else { fatalError(\"x\", line: 1) }"),
  // what does not parse is the compiler's to refuse
  ("precondition(a, \"x\"", "precondition(a, \"x\""),
])
func eachStopOfALineIsWritten(line: String, written: String) {
  #expect(textWithStops("\(line)\n") == "\(written)\n")
}

/// The text as the format writes its stops, before the layout.
private func textWithStops(_ text: String) -> String {
  withStopsThatSayWhy(text).map { $0.stops.withoutMarks($0.marked) } ?? text
}

/// One with no message has no reason to carry over, and one in an expression no place for a `guard`.
@Test func theFormatLeavesToTheRefusalWhatItCannotWrite() throws {
  let source = """
    func a(_ b: Bool) -> Int {
      precondition(b)
      let c = b ? 1 : preconditionFailure("x")
      if c == 2 { fatalError() }
      preconditionFailure()
    }

    """
  let test = "import Testing\n\n@Test func a() {\n  preconditionFailure(\"x\")\n}\n"
  try inRepository(["Sources/a.swift": source, "Tests/b.swift": test]) { folder in
    let changed = try rewriteToTheStandard(repository: folder)
    #expect(changed == [])
  }
  #expect(fixes(source).count == 4)
}

/// Linked into a program, it ends the program at the signal of a stop with the status a shell gives that signal: a process
/// that a signal ends leaves a report among macOS's, which keeps some 25 of one name and has no room for later ones.
private let endsAtTheSignalOfAStop = """
  #include <signal.h>
  #include <unistd.h>
  static void end(int number) { _exit(128 + number); }
  __attribute__((constructor)) static void catchStops(void) {
    signal(SIGTRAP, end);
    signal(SIGILL, end);
    signal(SIGABRT, end);
  }

  """

/// Built as a release is, each stops with the status it had, and now prints why.
@Test func aProgramWrittenByTheFormatStopsAsBeforeAndSaysWhy() throws {
  try inRepository(["main.swift": program, "ends.c": endsAtTheSignalOfAStop]) { folder in
    _ = try answer(["clang", "-c", "ends.c", "-o", "ends.o"], in: folder)
    func built(as name: String) throws -> [(end: End, log: String)] {
      _ = try answer(["swiftc", "-O", "main.swift", "ends.o", "-o", name], in: folder)
      return try atOnce(Array(0...13)) { n in
        try attemptInOneLog(
          ["env", "SWIFT_BACKTRACE=enable=no", "\(folder)/\(name)", "\(n)"], in: folder)
      }
    }
    let before = try built(as: "before")
    #expect(try rewriteToTheStandard(repository: folder) == ["main.swift"])
    let after = try built(as: "after")
    #expect(before.map(\.end) == after.map(\.end))
    for (n, stopped) in after.enumerated().dropFirst() {
      let ends = [SIGTRAP, SIGILL].map { End.exited(128 + $0) }
      #expect(ends.contains(stopped.end), "\(n): \(stopped)")
    }
    #expect(after[0].log == "ran on")
    let why = [
      "interpolated 1", "with a place", "by name", "with comments", "of two lines,\n  5",
      "by a function, 6", "under an #if", "of a chain", "whatever", "in a closure",
      "in a switch that is a value, 11", "of the library", "as before",
    ]
    for (n, why) in zip(1..., why) {
      #expect(after[n].log.contains("Fatal error: \(why)"), "\(n): \(after[n])")
      #expect(before[n].log.contains(why) == (n == 13), "\(n): \(before[n])")
    }
  }
}

/// The compiler wants a value after a `precondition(false, …)` and warns of any statement after a `fatalError`, so one
/// written by the format would not build in the standard's settings.
@Test(arguments: [
  "func f() -> Int {\n  precondition(false, \"x\")\n  return 0\n}\n",
  "func f() -> Int {\n  do {\n    precondition(false, \"x\")\n  }\n  return 0\n}\n",
])
func aStopWithStatementsAfterItIsLeftToItsWriter(text: String) {
  #expect(textWithStops(text) == text)
  #expect(
    swiftFindings(in: text, of: "Sources/a.swift", builtOnMacOS: true).contains {
      $0.contains("write fatalError(\"x\"), and delete the statements after it")
        && !$0.contains("one-gate format")
    })
}

/// A build that leaves the clause out runs what stands after its `#if`.
@Test func whatStandsAfterTheIfOfAStopIsNotToBeDeleted() {
  let text =
    "func f() -> Int {\n  #if DEBUG\n    precondition(false, \"x\")\n  #endif\n  return 0\n}\n"
  #expect(textWithStops(text) == text)
  let found = swiftFindings(in: text, of: "Sources/a.swift", builtOnMacOS: true)
  #expect(
    found.contains {
      $0.contains("write fatalError(\"x\"), and move the statements after its #if into the clauses")
        && !$0.contains("delete")
    }, "\(found)")
}

/// What stands after a `do` with a `catch` runs once that took an error.
@Test func whatStandsAfterADoThatCatchesIsNotToBeDeleted() {
  let text = """
    func f() -> Int {
      do {
        try g()
        precondition(false, "x")
      } catch { h() }
      return 0
    }

    """
  #expect(textWithStops(text) == text.replacing("precondition(false, ", with: "fatalError("))
  let found = swiftFindings(in: text, of: "Sources/a.swift", builtOnMacOS: true)
  #expect(
    found.contains { $0.contains("write fatalError(\"x\"), which one-gate format") }, "\(found)")
  #expect(!found.contains { $0.contains("delete") }, "\(found)")
}

/// The lines `one-gate format` says for the stops of `files`, and each file as it leaves it: with a finding of `rule`,
/// where one is given, which swift-format leaves to be mended by hand.
private func saidOfStops(
  in files: [String: String], leavingAFindingOf rule: String? = nil
) throws -> (lines: [String], left: [String: String]) {
  try inRepository(files) { folder in
    var said: [String] = []
    do {
      _ = try rewriteToTheStandard(repository: folder) { line in
        guard case .passed(let text) = line else {
          Issue.record("wanted no line of a failure, found \(line)")
          return
        }
        said.append(text)
      }
    } catch let refused as Refused {
      guard let rule, refused.description.contains("error: [\(rule)]") else { throw refused }
    }
    return (
      said,
      try files.reduce(into: [:]) {
        $0[$1.key] = try String(contentsOfFile: "\(folder)/\($1.key)", encoding: .utf8)
      }
    )
  }
}

private func place(_ place: String, _ message: String) -> String {
  "gate: \(place): written as a fatalError, its message carried over: \(message)"
}

/// UseEarlyExits writes the `else` that returns before the block it followed, so the second stop comes to stand first.
@Test func aStopTheLayoutMovesIsNamedWhereItThenStands() throws {
  let source = """
    func f(a: Bool, b: Bool, c: Bool) {
      if a {
        precondition(b, "one")
        print("a")
      } else {
        precondition(c, "two")
        return
      }
      if c { fatalError("two") }
    }

    """
  let said = try saidOfStops(in: ["a.swift": source])
  let lines = try #require(said.left["a.swift"]).split(
    separator: "\n", omittingEmptySubsequences: false)
  #expect(lines[2] == "    guard c else { fatalError(\"two\") }")
  #expect(lines[5] == "  guard b else { fatalError(\"one\") }")
  #expect(said.lines.dropLast() == [place("a.swift:3", "\"two\""), place("a.swift:6", "\"one\"")])
}

/// A mark one letter wider or narrower than fatalError would break the first of these lines, or keep the second whole.
@Test func aStopAsWideAsALineMayBeMovesNoLineAfterIt() throws {
  let (fits, isTooWide) = (String(repeating: "x", count: 67), String(repeating: "y", count: 68))
  let source = """
    func f(a: Bool) {
      precondition(a, "\(fits)")
      precondition(a, "\(isTooWide)")
      precondition(a, "last")
    }

    """
  let said = try saidOfStops(in: ["a.swift": source])
  let lines = try #require(said.left["a.swift"]).split(
    separator: "\n", omittingEmptySubsequences: false)
  #expect(lines[1] == "  guard a else { fatalError(\"\(fits)\") }")
  #expect(lines[3] == "    fatalError(\"\(isTooWide)\")")
  #expect(lines[5] == "  guard a else { fatalError(\"last\") }")
  #expect(
    said.lines.dropLast() == [
      place("a.swift:2", "\"\(fits)\""), place("a.swift:4", "\"\(isTooWide)\""),
      place("a.swift:6", "\"last\""),
    ])
}

/// The text has the name the first mark would be, which is no stop and stays.
@Test func aMessageThatIsNoStringAloneIsNamedByItsSourceAsItsWriterBrokeIt() throws {
  let source = #"""
    func fatal10000(_ n: Int, _ why: String) {
      precondition(n > 0, "of \(n)")
      precondition(n > 1, "a" + why)
      precondition(n > 2, String(describing: n), file: #file)
      Swift.preconditionFailure(/* said */ why)
    }
    func g(_ n: Int) {
      precondition(
        n > 0,
        """
        of two lines,
          \(n)
        """)
    }

    """#
  let said = try saidOfStops(in: ["a.swift": source], leavingAFindingOf: "NoBlockComments")
  #expect(
    said.lines.prefix(5) == [
      place("a.swift:2", #""of \(n)""#), place("a.swift:3", #""a" + why"#),
      place("a.swift:4", "String(describing: n)"), place("a.swift:5", "why"),
      place("a.swift:9", "\"\"\"\n    of two lines,\n      \\(n)\n    \"\"\""),
    ])
  #expect(said.left["a.swift"]?.hasPrefix("func fatal10000(") == true, "\(said.left)")
  #expect(said.left["a.swift"]?.components(separatedBy: "fatal10").count == 2, "\(said.left)")
}

/// The outer stop's message is shown as the file has it, with neither the inner stop's old name nor its mark.
@Test func aStopInTheMessageOfAnotherIsNamedAndShownAsWrittenInBoth() throws {
  let source = """
    func f(a: Bool) {
      precondition(
        a,
        {
          preconditionFailure("inner")
        }())
    }

    """
  let said = try saidOfStops(in: ["a.swift": source])
  let lines = try #require(said.left["a.swift"]).split(
    separator: "\n", omittingEmptySubsequences: false)
  #expect(lines[2] == "    fatalError(")
  #expect(lines[4] == "        fatalError(\"inner\")")
  #expect(
    said.lines.dropLast() == [
      place("a.swift:3", "{\n      fatalError(\"inner\")\n    }()"),
      place("a.swift:5", "\"inner\""),
    ])
}

/// swift-format takes none out: a layout without one is refused before the file is written, as the stop could not be named.
@Test func aLayoutThatLacksAStopIsRefusedByItsFileAndMessage() throws {
  let stops = try #require(withStopsThatSayWhy("precondition(a, \"x\")\n")).stops
  let refused = #expect(throws: Refused.self) { try stops.places(in: "let b = 1\n", of: "b.swift") }
  let said = try #require(refused?.description)
  #expect(said.hasPrefix("b.swift is left as it was"), "\(said)")
  #expect(said.contains("the stop whose message is \"x\""), "\(said)")
}

private let swiftFormatsLinterIsNotAsked = Line.passed(
  "gate: not asked what the layout leaves to be mended by hand, as the layout before it was refused: swift-format's "
    + "linter: run one-gate format again once that is mended")

/// The files before and after it are written and named, and it is whole and as it was.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root writes in a folder whatever its rights, so nothing there is refused: run this test as another user"
  ))
func aFileThatCannotBeWrittenLeavesNoStopWrittenAndNotNamed() throws {
  let source = "precondition(a, \"x\")\n"
  try inRepository(["a/a.swift": source, "b/b.swift": source, "c/c.swift": source]) { folder in
    let files = FileManager.default
    try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: "\(folder)/b")
    defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: "\(folder)/b") }
    var said: [Line] = []
    let refused = #expect(throws: Refused.self) {
      try rewriteToTheStandard(repository: folder) { said.append($0) }
    }
    let written = ["a/a.swift:1", "c/c.swift:1"].map { Line.passed(place($0, "\"x\"")) }
    #expect(Array(said.prefix(2)) == written)
    #expect(
      said.dropFirst(3) == [
        .passed(
          "gate: changed during this run, by the layout or by another's save: a/a.swift c/c.swift"),
        swiftFormatsLinterIsNotAsked,
      ])
    let description = try #require(refused?.description)
    #expect(
      description.hasPrefix("b/b.swift cannot be written: Permission denied: "), "\(description)")
    let left = try ["a/a", "b/b", "c/c"].map {
      try String(contentsOfFile: "\(folder)/\($0).swift", encoding: .utf8)
    }
    let laidOut = "guard a else { fatalError(\"x\") }\n"
    #expect(left == [laidOut, source, laidOut])
  }
}

/// As swift-format replaces a file, one its owner may not write too: written in place it would be half a file for a
/// moment, and the other name of a file with two would show what is written.
@Test func aFileWithAStopIsReplacedInOneGoAndKeepsItsMode() throws {
  let source = "precondition(a, \"x\")\n"
  try inRepository(["a.swift": source]) { folder in
    let files = FileManager.default
    try files.setAttributes([.posixPermissions: 0o550], ofItemAtPath: "\(folder)/a.swift")
    try files.linkItem(atPath: "\(folder)/a.swift", toPath: "\(folder)/.git/other")
    #expect(try rewriteToTheStandard(repository: folder) == ["a.swift"])
    #expect(try String(contentsOfFile: "\(folder)/.git/other", encoding: .utf8) == source)
    let mode = try files.attributesOfItem(atPath: "\(folder)/a.swift")[.posixPermissions] as? Int
    #expect(mode == 0o550)
  }
}

/// The next run finds each, once the other file is mended.
@Test func noStopIsWrittenOrNamedWhereTheLayoutRefusesAnotherFile() throws {
  let source = "precondition(a, \"x\")\n"
  try inRepository(["a.swift": source, "b.swift": "let b = (\n"]) { folder in
    var said: [Line] = []
    let refused = #expect(throws: Refused.self) {
      try rewriteToTheStandard(repository: folder) { said.append($0) }
    }
    let left =
      "\na.swift: left as before, not laid out and with no precondition or preconditionFailure written, "
    #expect(refused?.description.contains("b.swift:") == true, "\(refused?.description ?? "")")
    #expect(refused?.description.contains(left) == true, "\(refused?.description ?? "")")
    #expect(said == [swiftFormatsLinterIsNotAsked])
    let after = try String(contentsOfFile: "\(folder)/a.swift", encoding: .utf8)
    #expect(after == source)
  }
}
