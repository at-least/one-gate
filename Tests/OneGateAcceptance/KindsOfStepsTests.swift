import Foundation
import OneGate
import OneGateFixtures
import Testing

private func described(_ steps: String...) -> String {
  "{\"systems\": [\"linux\", \"macOS\"], \"parts\": [{\"part\": \"p\", \"steps\": [\(steps.joined(separator: ", "))]}]}"
}

/// Runs the part by hand, as the standard is not what these tests are of.
private func runs(_ words: String..., in folder: String) throws -> (end: End, log: String) {
  let words = words.isEmpty ? ["p"] : words
  return try attemptInOneLog([try besideTheTests("one-gate"), "test"] + words, in: folder)
}

/// Runs every step with bounds that run out once each of `files` is there, however long the machine takes to come there, and
/// `later` seconds on the clock of the bounds then, a minute where none is given, from when it goes on as the system's does
/// (`clock(until:)` of interrupted-gate).
private func runsUntil(_ files: String..., later: Int = 60, in folder: String) throws -> (
  end: End, log: String
) {
  try attemptInOneLog(
    [try besideTheTests("interrupted-gate"), "steps-that-hang", "later=\(later)"]
      + files.map { "\(folder)/\($0)" },
    in: folder, stoppingAfter: .seconds(secondsUntilATestGivesUp))
}

/// The clock `runsUntil` runs every step by stands still until the last of its files is there and goes on from when that came,
/// not from the start of the program: the time before, of a build and of swift test's start on a slow machine, is counted by
/// no bound, so a step's silence runs out before its `"stops-after"` as it does on a fast one. The slow order is made by
/// `asks-the-clock` without a load and without a long wait: asked at its start and again 2 s on, before the file is there,
/// the clock answers the same; asked once the file has come, it is the `later` given on, and by as much as the system says
/// went by since the file came, measured about that asking.
@Test func aClockThatStandsUntilAFileIsThereGoesOnFromWhenTheFileCame() throws {
  try inRepository(["a": "a"]) { folder in
    let (end, text) = try answeredInTime(
      [try besideTheTests("interrupted-gate"), "asks-the-clock", "\(folder)/comes", "2", "10"],
      in: folder)
    #expect(end == .exited(0), "\(text)")
    var told: [String: Double] = [:]
    for line in text.split(separator: "\n") {
      let words = line.split(separator: " ")
      guard words.count == 2, let value = Double(words[1]) else {
        throw Refused("asks-the-clock said: \(text)")
      }
      told[String(words[0])] = value
    }
    // it stood still for the 2 s, and the file came once they had gone by
    #expect(told["stood"] == 0, "\(text)")
    let made = try #require(told["made"], "\(text)")
    #expect(made >= 2, "\(text)")
    // and goes on from then: past the later seconds by what the system says of the time since the file came, taken before
    // that asking and after it
    let since = try #require(told["since"], "\(text)")
    let after = try #require(told["after"], "\(text)")
    let sinceAgain = try #require(told["since-again"], "\(text)")
    #expect((since...sinceAgain).contains(after), "\(text)")
  }
}

/// What a step past its bound had begun by then is the machine's to say: here it is nothing of its tests', which is told. The
/// silence of the tests is counted from the first record of a test on, so a run that came to no test is bounded by
/// `"stops-after"` alone, and is told as past its bound.
@Test func aSwiftTestPastItsBoundIsRefusedWhereNoneOfItsTestsRan() throws {
  try inRepository([
    ".gitignore": ".build/\n",
    "Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(name: "Kite", targets: [.testTarget(name: "KiteTests")])
    """,
    "Tests/KiteTests/KiteTests.swift": "import Testing\n\n@Test func flies() {}\n",
    "one-gate.json": """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"], "fix": "f"}],
      "steps": [{"step": "never", "stops-after": 2, "stops-when-silent": 1, "swift-test": {"package": "."},
        "under": ["sh", "-c", "sleep 900"], "reads": ["Package.swift", "Tests"]}]}]}
    """,
  ]) { folder in
    let never = try runs(in: folder)
    #expect(never.end == .exited(1), "\(never.log)")
    #expect(
      never.log.contains("ended with its stop past its bound of 2 s"),
      "\(never.log)")
    #expect(!never.log.contains("no test began or ended"), "\(never.log)")
    #expect(
      never.log.contains(
        ". End what it waited for (a test that hangs, a lock another process holds), or give it longer (\"stops-after\"), "
          + "as each test target's tests were to run and pass, KiteTests 1"), "\(never.log)")
    #expect(!never.log.contains("mend what failed"), "\(never.log)")
    #expect(
      never.log.contains(
        "no process of its tests was running as it hung, so no stack was read: "),
      "\(never.log)")
  }
}

/// A `"swift-test"` with no `"stops-when-silent"` runs in this version, as the installed 0.58.0 refuses the key on a `swift-test`:
/// bounded by `"stops-after"` alone, it says so as it begins, with after how many seconds a test that hangs is ended, the text
/// to write and that the next version refuses an entry without it, and passes; where it came to its `"stops-after"` it says the
/// same once more, as the last line before its refusal. With the key nothing is said.
@Test func aSwiftTestWithNoSilenceIsToldAsItBeginsAndOnceMoreAtItsBound() throws {
  try inRepository([
    ".gitignore": ".build/\n",
    "Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(name: "Kite", targets: [.testTarget(name: "KiteTests")])
    """,
    "Tests/KiteTests/KiteTests.swift": "import Testing\n\n@Test func flies() {}\n",
    "one-gate.json": """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"], "fix": "f"}],
      "steps": [
        {"step": "unit", "stops-when-silent": 30, "swift-test": {"package": "."}, "reads": ["Package.swift", "Tests"]},
        {"step": "bare", "swift-test": {"package": "."}, "reads": ["Package.swift", "Tests"]},
        {"step": "never", "stops-after": 2, "swift-test": {"package": "."},
          "under": ["sh", "-c", "sleep 900"], "reads": ["Package.swift", "Tests"]},
        {"step": "tick", "stops-after": 1, "swift-test": {"package": "."},
          "under": ["sh", "-c", "sleep 900"], "reads": ["Package.swift", "Tests"]}]}]}
    """,
  ]) { folder in
    let ran = try runs(in: folder)
    #expect(ran.end == .exited(1), "\(ran.log)")
    #expect(ran.log.contains("p: bare: 1 tests ran, as swift test list lists them"), "\(ran.log)")
    #expect(ran.log.contains("ended with its stop past its bound of 2 s"), "\(ran.log)")
    let lines = ran.log.split(separator: "\n").map(String.init)
    let told = lines.filter { $0.contains("has no \"stops-when-silent\" written") }
    #expect(told == [bareTold, neverTold, neverTold, tickTold, tickTold], "\(ran.log)")
    // as it begins, before swift test's warnings are told, and once more after them, as the last line before the refusal
    let warnings = try #require(
      lines.firstIndex { $0.hasPrefix("p: never: its output") }, "\(ran.log)")
    let ofNever = lines.indices.filter { lines[$0] == neverTold }
    let first = try #require(ofNever.first, "\(ran.log)")
    let last = try #require(ofNever.last, "\(ran.log)")
    #expect(ofNever.count == 2, "\(ran.log)")
    #expect(first < warnings, "\(ran.log)")
    #expect(last > warnings, "\(ran.log)")
    #expect(
      lines.dropFirst(last + 1).first?.hasPrefix("p: never failed after") == true, "\(ran.log)")
  }
}

/// What each step with no `"stops-when-silent"` is told: `bare`, whose `"stops-after"` is the library's; `never`, of 2 s, where
/// the text is one OneGate takes, under that bound; and `tick`, of 1 s, under which no whole number of seconds is, so the text
/// raises the bound. Each is a text that, followed to the letter, OneGate takes (`aSwiftTestsSilenceWhereWrittenIsHeldUnderItsStopsAfter`).
private let bareTold =
  "p: bare has no \"stops-when-silent\" written, so a test that hangs is ended by \"stops-after\" alone, after 3600 s, "
  + "the library's bound where none is written: write \"stops-when-silent\": 120, which ends the step once no test began "
  + "or ended for that long in its event stream, above the longest time in which one test of it runs alone (one-gate "
  + "times names the slowest); the next version of OneGate refuses a \"swift-test\" without it"

private let neverTold =
  "p: never has no \"stops-when-silent\" written, so a test that hangs is ended by \"stops-after\" alone, after 2 s: write "
  + "\"stops-when-silent\": 1, which ends the step once no test began or ended for that long in its event stream, above the "
  + "longest time in which one test of it runs alone (one-gate times names the slowest); the next version of OneGate refuses "
  + "a \"swift-test\" without it"

private let tickTold =
  "p: tick has no \"stops-when-silent\" written, so a test that hangs is ended by \"stops-after\" alone, after 1 s: no whole "
  + "number of seconds is under 1, so raise \"stops-after\" and write \"stops-when-silent\" under it, as \"stops-after\": 2 "
  + "and \"stops-when-silent\": 1, which ends the step once no test began or ended for that long in its event stream, above "
  + "the longest time in which one test of it runs alone (one-gate times names the slowest); the next version of OneGate "
  + "refuses a \"swift-test\" without it"

/// By the native build system the tests of every target run in one process, and by the other each target's in one of its
/// own, one after another. What a test that hangs was doing is read before it is ended, as nothing is left to ask
/// afterwards, and one that waits suspended stands on no thread. The clock of the bounds stands still until both that never
/// end stand where they wait, and is 10 s on then, going on from then as the system's does and not from the program's start,
/// so that the build and swift test's start, however long they take on a loaded machine, are none of its bounds
/// (`aClockThatStandsUntilAFileIsThereGoesOnFromWhenTheFileCame`): the silence of the tests, 30 s, runs out before the step's
/// 60 s, whether the others ended by then or not. A program between, here one that starts swift test in a group of its own,
/// ends by itself, its cleanup done.
@Test(arguments: ["", #", "build-system": "native""#])
func aSwiftTestThatHangsIsRefusedWithTheFunctionsItsThreadsStoodIn(system: String) throws {
  let words = system.isEmpty ? "" : #", "--build-system", "native""#
  try inRepository([
    ".gitignore": ".build/\n",
    "Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(
      name: "Kite",
      targets: [
        .target(name: "Kite"), .testTarget(name: "KiteTests", dependencies: ["Kite"]),
        .testTarget(name: "OtherTests"), .testTarget(name: "MoreTests"),
      ])
    """,
    "Sources/Kite/Kite.swift": """
    import Foundation

    public func waitForTheString() {
      note("hangs")
      Thread.sleep(forTimeInterval: 600)
    }

    public func note(_ name: String) {
      guard FileManager.default.createFile(atPath: ".build/\\(name)", contents: nil) else {
        fatalError(".build/\\(name) cannot be written")
      }
    }
    """,
    "Tests/KiteTests/KiteTests.swift": """
    import Kite
    import Testing

    @Suite(.serialized) struct InTurn {
      @Test func flies() {}
      @Test func hangs() { waitForTheString() }
    }
    @Test func waits() async {
      await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in note("waits") }
    }
    """,
    "Tests/OtherTests/OtherTests.swift": "import Testing\n\n@Test func other() {}\n",
    "Tests/MoreTests/MoreTests.swift": "import Testing\n\n@Test func more() {}\n",
    "between.sh": """
    perl -e 'setpgrp(0, 0); exec(@ARGV)' "$@"
    echo ended >.build/between
    """,
    "one-gate.json": """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"\(words)], "fix": "f"}],
      "steps": [{"step": "unit", "stops-after": 60, "stops-when-silent": 30, "swift-test": {"package": "."\(system)},
        "under": ["sh", "between.sh"], "reads": ["Package.swift", "Sources", "Tests", "between.sh"]}]}]}
    """,
  ]) { folder in
    let hung = try runsUntil(".build/hangs", ".build/waits", later: 10, in: folder)
    #expect(hung.end == .exited(1), "\(hung.log)")
    #expect(
      hung.log.contains(
        "as it hung, a thread stood in waitForTheString() (Sources/Kite/Kite.swift:5), called by InTurn.hangs() "
          + "(Tests/KiteTests/KiteTests.swift:6)\nthe stacks of every thread as it hung: "),
      "\(hung.log)")
    let silent = try #require(
      hung.log.firstMatch(
        of:
          /as for ([0-9.]+) s no test began or ended in its event stream, past the 30 s that "stops-when-silent" gives/
      )?.output.1, "\(hung.log)")
    #expect(Double(silent).map { $0 >= 30 && $0 < 40 } == true, "\(hung.log)")
    #expect(
      hung.log.contains(", with 2 tests under way, among which the one that hangs is: "),
      "\(hung.log)")
    for test in [
      "KiteTests.InTurn/hangs() (KiteTests.swift:6:4)", "KiteTests.waits() (KiteTests.swift:8:2)",
    ] {
      #expect(hung.log.contains(test), "\(hung.log)")
    }
    #expect(
      FileManager.default.fileExists(atPath: "\(folder)/.build/between"), "\(hung.log)")
    let record = try String(
      contentsOfFile: "\(folder)/.git/gate-records/steps/p/unit", encoding: .utf8)
    // its own kind, and that of the check of its part, which it rests on
    for kind in ["run", "swift-test"] { #expect(record.contains(", \(kind) "), "\(record)") }
    let lines = hung.log.split(separator: "\n")
    #if os(Linux)
      // the last of them swift test holds until the process of the tests has ended
      let stacks = try #require(
        lines.first { $0.hasPrefix("the stacks of every thread as it hung: ") })
      let file = try #require(stacks.split(separator: " ").last { $0.hasPrefix("/") })
      let whole = try String(contentsOfFile: String(file), encoding: .utf8)
      #expect(whole.contains("\nBacktrace took "), "\(whole)")
    #endif
    #expect(!lines.contains { $0.hasPrefix("the tests started and not ended: ") }, "\(hung.log)")
  }
}

/// A run whose tests fall silent is ended as soon as nothing began or ended for `"stops-when-silent"`, so the build and swift
/// test's start before the first test cost nothing of it. The refusal tells how long nothing came and the bound, names the one
/// test under way as the one that hangs, with its place, tells the stacks as at `"stops-after"`, and ends with what to do.
@Test(arguments: ["", #", "build-system": "native""#])
func aSwiftTestWhoseTestsFallSilentIsEndedAndNamesTheTestUnderWay(system: String) throws {
  let words = system.isEmpty ? "" : #", "--build-system", "native""#
  try inRepository([
    ".gitignore": ".build/\n",
    "Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(name: "Kite", targets: [.testTarget(name: "KiteTests")])
    """,
    "Tests/KiteTests/KiteTests.swift": """
    import Foundation
    import Testing

    @Test func passes() {}
    @Test func hangs() { Thread.sleep(forTimeInterval: 90) }
    """,
    "one-gate.json": """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"\(words)], "fix": "f"}],
      "steps": [{"step": "unit", "stops-after": 600, "stops-when-silent": 2, "swift-test": {"package": "."\(system)},
        "reads": ["Package.swift", "Tests"]}]}]}
    """,
  ]) { folder in
    let hung = try runs(in: folder)
    #expect(hung.end == .exited(1), "\(hung.log)")
    #expect(hung.log.contains("swift test ended with its stop by its caller"), "\(hung.log)")
    #expect(
      hung.log.contains(
        "as for "),
      "\(hung.log)")
    #expect(
      hung.log.contains(
        " s no test began or ended in its event stream, past the 2 s that \"stops-when-silent\" gives, "
          + "with one test under way, which hangs: KiteTests.hangs() (KiteTests.swift:5:2)"),
      "\(hung.log)")
    #expect(hung.log.contains("as it hung, a thread stood in "), "\(hung.log)")
    #expect(hung.log.contains("do not run it again as it is"), "\(hung.log)")
    // as for any other end of the step, the warnings of its tests are told before the refusal, and that there was none
    let lines = hung.log.split(separator: "\n").map(String.init)
    let quiet = try #require(
      lines.firstIndex { $0 == "p: unit: its output holds no warning of its tests" }, "\(hung.log)")
    #expect(lines[quiet + 1].hasPrefix("p: unit failed after"), "\(hung.log)")
    // no sooner than its bound, and within it and a small margin: the stacks of the tests' processes are taken before it is
    // ended
    let silent = try #require(hung.log.firstMatch(of: /as for ([0-9.]+) s no test began/)?.output.1)
    #expect(Double(silent).map { $0 >= 2 && $0 < 20 } == true, "\(hung.log)")
    let failed = try #require(hung.log.firstMatch(of: /unit failed after ([0-9.]+)s/)?.output.1)
    #expect(Double(failed).map { $0 < 30 } == true, "\(hung.log)")
  }
}

/// A run ended by the silence of its tests tells the warnings its tests recorded before its refusal, as one that failed and one
/// that came to its `"stops-after"` do, and ends with the entry's `"fix"`: neither was told or ended so before, as the run did not
/// come back to the step from the refusal of its silence.
@Test func aSwiftTestEndedByTheSilenceOfItsTestsTellsItsWarningsAndEndsWithTheFixOfItsEntry() throws
{
  try inRepository([
    ".gitignore": ".build/\n",
    "Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(name: "Kite", targets: [.testTarget(name: "KiteTests")])
    """,
    "Tests/KiteTests/KiteTests.swift": """
    import Foundation
    import Testing

    @Test func warns() { Issue.record("its wing", severity: .warning) }
    @Test func hangs() { Thread.sleep(forTimeInterval: 90) }
    """,
    "one-gate.json": """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"], "fix": "f"}],
      "steps": [{"step": "unit", "stops-after": 600, "stops-when-silent": 2, "swift-test": {"package": "."},
        "fix": "mend what hangs", "reads": ["Package.swift", "Tests"]}]}]}
    """,
  ]) { folder in
    let hung = try runs(in: folder)
    #expect(hung.end == .exited(1), "\(hung.log)")
    #expect(
      hung.log.contains(
        " s no test began or ended in its event stream, past the 2 s that \"stops-when-silent\" gives, "
          + "with one test under way, which hangs: KiteTests.hangs() (KiteTests.swift:5:2)"),
      "\(hung.log)")
    // the warnings are told before the refusal, each with its test, its place and its words
    let lines = hung.log.split(separator: "\n").map(String.init)
    let warnings = try #require(
      lines.firstIndex { $0 == "p: unit: its tests recorded 1 warning" }, "\(hung.log)")
    #expect(
      lines[warnings + 1].hasPrefix("p: unit: warning: warns() at KiteTests.swift:4:"),
      "\(hung.log)")
    #expect(lines[warnings + 1].hasSuffix(": its wing"), "\(hung.log)")
    let failed = try #require(
      lines.firstIndex { $0.hasPrefix("p: unit failed after") }, "\(hung.log)")
    #expect(warnings < failed, "\(hung.log)")
    // the refusal ends with what to do and the entry's "fix", as each failure of the step does
    #expect(
      lines.contains {
        $0.hasSuffix("do not run it again as it is: mend what hangs")
      }, "\(hung.log)")
    #expect(!hung.log.contains("mend the test that hangs"), "\(hung.log)")
  }
}

/// A record of Swift Testing's event stream too long to be held, of a case's start, is read as far as its kind as the run goes
/// on: nothing is taken of a case but that it began, and the step is held to the silence of its tests, which names the test that
/// hangs and not the one whose case's argument is long. A case's argument of over a megabyte makes such a record.
@Test func aSwiftTestWhoseStreamHoldsARecordOfACaseTooLongToBeHeldIsHeldToTheSilence() throws {
  try inRepository([
    ".gitignore": ".build/\n",
    "Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(name: "Kite", targets: [.testTarget(name: "KiteTests")])
    """,
    "Tests/KiteTests/KiteTests.swift": """
    import Foundation
    import Testing

    @Test(arguments: [String(repeating: "x", count: 1_200_000)]) func cases(n: String) {}
    @Test func hangs() { Thread.sleep(forTimeInterval: 90) }
    """,
    "one-gate.json": """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"], "fix": "f"}],
      "steps": [{"step": "unit", "stops-after": 600, "stops-when-silent": 2, "swift-test": {"package": "."},
        "reads": ["Package.swift", "Tests"]}]}]}
    """,
  ]) { folder in
    let ended = try runs(in: folder)
    #expect(ended.end == .exited(1), "\(ended.log)")
    #expect(
      ended.log.contains(
        " s no test began or ended in its event stream, past the 2 s that \"stops-when-silent\" gives, "
          + "with one test under way, which hangs: KiteTests.hangs() (KiteTests.swift:5:2)"),
      "\(ended.log)")
    #expect(!ended.log.contains("were not read as the run went on"), "\(ended.log)")
  }
}

/// One test hangs by a blocking call beside others that go on for longer than the bound: the step is ended only once they are
/// done, as each that ends ends the silence, and not while anything began or ended, so that the refusal, with how long nothing
/// came, which is the bound and a look, names the one test left under way.
@Test func aSwiftTestIsEndedOnlyOnceTheTestsThatGoOnAreDone() throws {
  try inRepository([
    ".gitignore": ".build/\n",
    "Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(name: "Kite", targets: [.testTarget(name: "KiteTests")])
    """,
    "Tests/KiteTests/KiteTests.swift": """
    import Foundation
    import Testing

    @Test func hangs() { Thread.sleep(forTimeInterval: 90) }
    @Test(.serialized, arguments: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]) func cases(n: Int) {
      Thread.sleep(forTimeInterval: 1.2)
    }
    """,
    "one-gate.json": """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"], "fix": "f"}],
      "steps": [{"step": "unit", "stops-after": 600, "stops-when-silent": 3, "swift-test": {"package": "."},
        "reads": ["Package.swift", "Tests"]}]}]}
    """,
  ]) { folder in
    let hung = try runs(in: folder)
    #expect(hung.end == .exited(1), "\(hung.log)")
    #expect(
      hung.log.contains(
        "with one test under way, which hangs: KiteTests.hangs() (KiteTests.swift:4:2)"),
      "\(hung.log)")
    let silent = try #require(hung.log.firstMatch(of: /as for ([0-9.]+) s no test began/)?.output.1)
    #expect(Double(silent).map { $0 >= 3 && $0 < 10 } == true, "\(hung.log)")
    // the twelve cases take 14.4 s in all, and the step was ended once they were done
    let failed = try #require(hung.log.firstMatch(of: /unit failed after ([0-9.]+)s/)?.output.1)
    #expect(Double(failed).map { $0 >= 17 && $0 < 60 } == true, "\(hung.log)")
  }
}

/// A queue of many tests over a narrow pool, longer in all than the bound, and a test that takes long but less than the bound,
/// are left alone: no silence lasts, as one ends as the next begins.
@Test func aQueueOfTestsLongerInAllThanTheSilenceIsLeftAlone() throws {
  try inRepository([
    ".gitignore": ".build/\n",
    "Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(name: "Kite", targets: [.testTarget(name: "KiteTests")])
    """,
    "Tests/KiteTests/KiteTests.swift": """
    import Foundation
    import Testing

    @Test func slow() { Thread.sleep(forTimeInterval: 4) }
    @Suite(.serialized) struct Queue {
      @Test func one() { Thread.sleep(forTimeInterval: 1) }
      @Test func two() { Thread.sleep(forTimeInterval: 1) }
      @Test func three() { Thread.sleep(forTimeInterval: 1) }
      @Test func four() { Thread.sleep(forTimeInterval: 1) }
      @Test func five() { Thread.sleep(forTimeInterval: 1) }
      @Test func six() { Thread.sleep(forTimeInterval: 1) }
      @Test func seven() { Thread.sleep(forTimeInterval: 1) }
      @Test func eight() { Thread.sleep(forTimeInterval: 1) }
      @Test func nine() { Thread.sleep(forTimeInterval: 1) }
      @Test func ten() { Thread.sleep(forTimeInterval: 1) }
    }
    """,
    "one-gate.json": """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"], "fix": "f"}],
      "steps": [{"step": "unit", "stops-after": 600, "stops-when-silent": 5, "swift-test": {"package": "."},
        "reads": ["Package.swift", "Tests"]}]}]}
    """,
  ]) { folder in
    let passed = try runs(in: folder)
    #expect(passed.end == .exited(0), "\(passed.log)")
    #expect(
      passed.log.contains("unit: 11 tests ran, as swift test list lists them"), "\(passed.log)")
  }
}

/// By the default build system SwiftPM runs the test products one after the other, each in a process of its own, and joins
/// their event streams into the file given only once the last has ended: the stream of each is read where SwiftPM keeps it
/// meanwhile, so a test that hangs in one of them is ended within the silence as well.
@Test func aTestThatHangsInASecondTestProductIsEndedWithinTheSilence() throws {
  try inRepository([
    ".gitignore": ".build/\n",
    "Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(
      name: "Kite", targets: [.testTarget(name: "ATests"), .testTarget(name: "BTests")])
    """,
    "Tests/ATests/ATests.swift": "import Testing\n\n@Test func a() {}\n",
    "Tests/BTests/BTests.swift": """
    import Foundation
    import Testing

    @Test func bHangs() { Thread.sleep(forTimeInterval: 90) }
    """,
    "one-gate.json": """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"], "fix": "f"}],
      "steps": [{"step": "unit", "stops-after": 600, "stops-when-silent": 2, "swift-test": {"package": "."},
        "reads": ["Package.swift", "Tests"]}]}]}
    """,
  ]) { folder in
    let hung = try runs(in: folder)
    #expect(hung.end == .exited(1), "\(hung.log)")
    #expect(
      hung.log.contains(
        "with one test under way, which hangs: BTests.bHangs() (BTests.swift:4:2)"), "\(hung.log)")
    let failed = try #require(hung.log.firstMatch(of: /unit failed after ([0-9.]+)s/)?.output.1)
    #expect(Double(failed).map { $0 < 30 } == true, "\(hung.log)")
  }
}

@Test func nodesTestsRunAndAFileOfNoneIsRefused() throws {
  let test = "import { test, describe } from 'node:test';\n"
  // a folder as a router names one, which node would read as a pattern
  let other = "web/[id] (group)/b.test.ts"
  try inRepository([
    "web/a.test.ts": test
      + "test('one', () => {});\ntest('away', { skip: 'no server' }, () => {});\ntest('bare', { skip: true }, () => {});\n"
      // a reason may be of any type
      + "test('five', (t) => t.skip(5));\ntest('error', (t) => t.skip(new Error('refused')));\n",
    other: test + "test('two', () => {});\n",
    "one-gate.json": described(
      #"{"step": "web", "node-test": {"among": ["web"]}, "reads": ["web"]}"#),
  ]) { folder in
    let passed = try runs(in: folder)
    #expect(passed.end == .exited(0), "\(passed.log)")
    #expect(
      passed.log.contains(
        "web: 6 tests of 2 files ran, 4 of them skipped: away (the reason given: no server); bare (no reason was given); "
          + "five (the reason given: 5); error (the reason given: Error: refused)"
      ), "\(passed.log)"
    )
    func refuses(_ text: String, _ why: String) throws {
      try write([other: text], in: folder)
      let refused = try runs(in: folder)
      #expect(refused.end == .exited(1), "\(text)")
      #expect(refused.log.contains(why), "\(refused.log)")
    }
    try refuses("\n", "/\(other)\neach file above holds no test or ended before its tests did")
    // node ends with 0, and says the file's one test passed
    try refuses(
      test + "test('ends', () => process.exit(0));\ntest('bad', () => { throw new Error('b') });\n",
      "/\(other)\neach file above holds no test or ended before its tests did")
    try refuses(
      test + "describe('none', () => {});\n", "/\(other)\nno test is in the files above")
    try refuses(
      test + "test('later', { todo: 'soon' }, () => { throw new Error('b') });\n",
      "later\nthe tests above failed, and node lets each pass")
    try refuses(test + "test('bad', () => { throw new Error('planted') });\n", "- bad")
    let thrown = try runs(in: folder).log
    #expect(thrown.contains("error: 'planted'"), "\(thrown)")
  }
}

#if os(Linux)  // no Mac of ours has the Java Gradle needs, as Android is built on Linux
  /// A Gradle of the tests' own, which writes the reports it is told to.
  @Test func aGradleTaskThatReportsFewerTestsThanAreDeclaredIsRefused() throws {
    let gradlew = """
      #!/bin/sh
      if [ -f report ]; then
        mkdir -p app/build/test-results/test
        cp report app/build/test-results/test/TEST-a.xml
      fi
      echo "gradlew was given $*"

      """
    func report(_ tests: Int) -> String {
      "<testsuite name=\"A\" tests=\"\(tests)\" skipped=\"0\" failures=\"0\" errors=\"0\"></testsuite>\n"
    }
    try inRepository([
      "sdk/gradlew": gradlew, "sdk/report": report(2), ".gitignore": "build/\n",
      "sdk/app/src/test/ATest.kt": "@Test fun a() {}\n",
      "sdk/app/src/test/BTest.java": "class BTest {\n  @Test\n  public void b() {}\n}\n",
      "one-gate.json": described(
        #"{"step": "unit", "gradle-test": {"project": "sdk", "task": ":app:test", "sources": ["sdk/app/src/test"]}, "reads": ["sdk"]}"#
      ),
    ]) { folder in
      try makeExecutable("\(folder)/sdk/gradlew")
      let passed = try runs(in: folder)
      #expect(passed.end == .exited(0), "\(passed.log)")
      #expect(
        passed.log.contains("unit: 2 tests ran, as sdk/app/src/test declare"),
        "\(passed.log)")
      try write(["sdk/report": report(1)], in: folder)
      let fewer = try runs(in: folder)
      #expect(fewer.end == .exited(1))
      #expect(fewer.log.contains("declare 2 tests"), "\(fewer.log)")
      #expect(
        fewer.log.contains(":app:test --rerun --console=plain"), "\(fewer.log)")

      // a file of tests that is deleted and not yet committed declares none
      try FileManager.default.removeItem(atPath: "\(folder)/sdk/app/src/test/BTest.java")
      let deleted = try runs(in: folder)
      #expect(deleted.end == .exited(0), "\(deleted.log)")
      #expect(deleted.log.contains("unit: 1 tests ran"), "\(deleted.log)")
      try git(["checkout", "--quiet", "sdk/app/src/test/BTest.java"], in: folder)

      // the reports of the run before are still there, and are none of this one's
      try write(["sdk/report": report(2)], in: folder)
      #expect(try runs(in: folder).end == .exited(0))
      try FileManager.default.removeItem(atPath: "\(folder)/sdk/report")
      let none = try runs(in: folder)
      #expect(none.end == .exited(1))
      #expect(
        none.log.contains(
          "passed and wrote no JUnit report in sdk/app/build/test-results/test: where the task is a module's"
        ),
        "\(none.log)")
    }
  }

  /// Gradle stops at the first task that fails, which the plant's always does.
  @Test func aModuleGradleDidNotReadForThePlantIsRefused() throws {
    let gradlew = """
      #!/bin/sh
      case "$*" in *--continue*) ;; *) echo "Gradle would stop at the plant"; exit 1 ;; esac
      echo "> Task :a:detekt FAILED"
      echo "$PWD/a/DetektPlant.kt:4:5 The method println is forbidden. [ForbiddenMethodCall]"
      echo "$PWD/a/DetektPlant.kt:7:1 It has a platform type. [HasPlatformType]"
      if [ -f broken ]; then
        echo "> Task :b:detekt FAILED"
        printf "Execution failed for task ':b:detekt'.\\n> Could not resolve all files.\\n"
      fi
      printf "Execution failed for task ':a:detekt'.\\n> Analysis failed with 2 issues.\\n"
      exit 1

      """
    try inRepository([
      "sdk/gradlew": gradlew, "sdk/a/A.kt": "", "sdk/b/B.kt": "",
      "one-gate.json": described(
        #"{"step": "detekt", "gradle-detekt": {"project": "sdk", "task": "detekt", "plant": {"kotlin-package": "a", "folder": "sdk/a"}}, "reads": ["sdk"]}"#
      ),
    ]) { folder in
      try makeExecutable("\(folder)/sdk/gradlew")
      let passed = try runs(in: folder)
      #expect(passed.end == .exited(0), "\(passed.log)")
      try write(["sdk/broken": ""], in: folder)
      let broken = try runs(in: folder)
      #expect(broken.end == .exited(1))
      #expect(
        broken.log.contains(":b:detekt failed by no finding of detekt's"),
        "\(broken.log)")
    }
  }
#endif

/// A step by hand has what it needs: the step that leaves it runs first.
@Test func aStepByHandRunsWhatItNeedsFirst() throws {
  try inRepository([
    "src/a": "1", ".gitignore": "made\n",
    "one-gate.json": described(
      #"{"step": "make", "run": ["sh", "-c", "echo 1 > made"], "reads": ["src"], "fix": "f"}"#,
      #"{"step": "other", "run": ["false"], "reads": ["src"], "fix": "f"}"#,
      #"{"step": "use", "run": ["cat", "made"], "needs": ["make"], "reads": ["src"], "fix": "f"}"#),
  ]) { folder in
    let one = try runs("--step", "p/use", in: folder)
    #expect(one.end == .exited(0), "\(one.log)")
    #expect(one.log.contains("p: passed make use"), "\(one.log)")
  }
}

#if os(macOS)
  private let probe = """
    name: Probe
    settings:
      base:
        SWIFT_VERSION: "6.0"
        CODE_SIGN_IDENTITY: "-"
        GENERATE_INFOPLIST_FILE: YES
        PRODUCT_BUNDLE_IDENTIFIER: example.$(TARGET_NAME)
    targets:
      ProbeTests:
        type: bundle.unit-test
        platform: macOS
        deploymentTarget: "15.0"
        sources: [Tests]
    schemes:
      Probe:
        build: { targets: { ProbeTests: [test] } }
        test: { targets: [ProbeTests] }

    """

  private func step(_ name: String, _ more: String = "") -> String {
    """
    {"step": "\(name)", "only-on": "macOS", "reads": ["Tests", "project.yml"], "xcodebuild-test": {
      "project": "Probe.xcodeproj", "scheme": "Probe", "destination": "platform=macOS", "derived-data": "dd"\(more)}}
    """
  }

  @Test func aSchemesTestsRunAndOneThatNoStepNamesFailsTheGate() throws {
    let tests = """
      import Testing
      import XCTest

      @Test(arguments: [1, 2]) func numbers(n: Int) {}
      @Suite struct Outer {
        @Test func one() {}
      }
      class Base: XCTestCase {}
      final class Old: Base {
        func testOne() {}
        func testAway() throws { throw XCTSkip("no server") }
      }

      """
    try inRepository([
      "project.yml": probe, "Tests/Tests.swift": tests, ".gitignore": "dd/\n*.xcodeproj/\n",
      "one-gate.json": described(step("all")),
    ]) { folder in
      try run(
        ["xcodegen", "generate", "--quiet"], in: folder, output: .ofThisProcess,
        errors: .ofThisProcess)
      let all = try runs(in: folder)
      #expect(all.end == .exited(0), "\(all.log)")
      #expect(
        all.log.contains(
          "all: 4 tests ran, as xcodebuild lists them, 1 of them skipped: ProbeTests/Old/testAway() (the reason given: no server); of no test: ProbeTests/Base"
        ), "\(all.log)")
      for (text, name) in [("Outer/one", "a suite's"), ("numbers", "one with arguments")] {
        let one = try runs("--step", "p/all", "--filter", text, in: folder)
        #expect(one.end == .exited(0), "\(name): \(one.log)")
        #expect(
          one.log.contains("all: 1 tests ran, as xcodebuild lists them"),
          "\(name): \(one.log)")
      }
      let none = try runs("--step", "p/all", "--filter", "Inner", in: folder)
      #expect(none.end == .exited(1))
      #expect(
        none.log.contains(
          "no test of p/all has a name that holds \"Inner\", of the 4 that xcodebuild built for it: "
        ),
        "\(none.log)")

      try write(
        ["one-gate.json": described(step("old", ", \"only-testing\": [\"ProbeTests/Old\"]"))],
        in: folder)
      let some = try runs(in: folder)
      #expect(some.end == .exited(1))
      #expect(
        some.log.contains(
          "ProbeTests/Outer/one() ProbeTests/numbers(n:)\nno \"xcodebuild-test\" of one-gate.json runs the tests above"
        ),
        "\(some.log)")
      #expect(
        some.log.contains(
          "this was refused after the build and its listing, before any test ran"),
        "\(some.log)")

      try write(
        [
          "one-gate.json": described(step("all")),
          "Tests/Tests.swift": tests + "@Test func bad() { #expect(1 == 2) }\n",
        ], in: folder)
      let failed = try runs(in: folder)
      #expect(failed.end == .exited(1))
      #expect(
        failed.log.contains("xcodebuild ended with exit status 65"),
        "\(failed.log)")
      #expect(failed.log.contains("the run's whole record: "), "\(failed.log)")
    }
  }

  /// By the record that this Mac's own Xcode writes. No suite's scope records one here, as XCTest crashes at that.
  @Test func theWarningsOfASchemesTestsAreToldWhetherTheRunPassesOrFails() throws {
    let tests = """
      import Testing

      @Test func one() { Issue.record("its first line\\nits second line", severity: .warning) }
      @Test func two() {
        Issue.record("the first", severity: .warning)
        Issue.record("the second", severity: .warning)
      }
      @Test(arguments: [1, 2]) func cases(n: Int) { Issue.record("of \\(n)", severity: .warning) }

      """
    try inRepository([
      "project.yml": probe, "Tests/Tests.swift": tests, ".gitignore": "dd/\n*.xcodeproj/\n",
      "one-gate.json": described(step("all")),
    ]) { folder in
      try run(
        ["xcodegen", "generate", "--quiet"], in: folder, output: .ofThisProcess,
        errors: .ofThisProcess)
      func tellsEachWarning(_ said: String) {
        for line in [
          "all: the run's record holds 5 warnings of its tests",
          "all: warning: ProbeTests/one() at Tests.swift:3: its first line its second line\n",
          "all: warning: ProbeTests/two() at Tests.swift:5: the first\n",
          "all: warning: ProbeTests/two() at Tests.swift:6: the second\n",
          "all: warning: ProbeTests/cases(n:) with the arguments 1 at Tests.swift:8: of 1\n",
          "all: warning: ProbeTests/cases(n:) with the arguments 2 at Tests.swift:8: of 2\n",
        ] {
          #expect(said.contains(line), "\(line)\n\(said)")
        }
      }
      let passed = try runs(in: folder)
      #expect(passed.end == .exited(0), "\(passed.log)")
      tellsEachWarning(passed.log)
      try write(
        ["Tests/Tests.swift": tests + "@Test func bad() { #expect(1 == 2) }\n"], in: folder)
      let failed = try runs(in: folder)
      #expect(failed.end == .exited(1))
      tellsEachWarning(failed.log)
    }
  }

  /// The run is of what was built before it: a build setting `under` adds reaches nothing, and a variable reaches the tests.
  @Test func whatUnderFindsAtTheRunReachesTheTestsByTheirEnvironmentAlone() throws {
    let under = step("all").replacing(
      "\"step\": \"all\"", with: "\"step\": \"all\", \"under\": [\"scripts/under.sh\"]"
    ).replacing("[\"Tests\", ", with: "[\"Tests\", \"scripts\", ")
    try inRepository([
      "project.yml": probe, ".gitignore": "dd/\n*.xcodeproj/\n", "one-gate.json": described(under),
      "scripts/under.sh": "#!/bin/sh\nTEST_RUNNER_ADDRESS=here exec \"$@\"\n",
      "Tests/Tests.swift": """
      import Foundation
      import Testing

      @Test func isGivenTheAddress() {
        #expect(ProcessInfo.processInfo.environment["ADDRESS"] == "here")
      }

      """,
    ]) { folder in
      try run(
        ["xcodegen", "generate", "--quiet"], in: folder, output: .ofThisProcess,
        errors: .ofThisProcess)
      try makeExecutable("\(folder)/scripts/under.sh")
      let given = try runs(in: folder)
      #expect(given.end == .exited(0), "\(given.log)")

      try write(["scripts/under.sh": "#!/bin/sh\nexec \"$@\" ADDRESS=here\n"], in: folder)
      try makeExecutable("\(folder)/scripts/under.sh")
      let setting = try runs(in: folder)
      #expect(setting.end == .exited(1))
      #expect(
        setting.log.contains(
          "\"under\" gave the run the build settings ADDRESS = here, and the run builds nothing: "),
        "\(setting.log)")
    }
  }

  /// What a test that hangs was doing is read before it is ended, as nothing is left to ask afterwards. The silence is
  /// counted from the line that says it began, which the program between has passed on before it makes the file.
  @Test func aRunOfXcodebuildThatFallsSilentIsEnded() throws {
    let silent = step("all").replacing(
      "\"step\": \"all\"",
      with: "\"step\": \"all\", \"stops-when-silent\": 1, \"under\": [\"sh\", \"between.sh\"]"
    )
    .replacing("\"reads\": [", with: "\"reads\": [\"between.sh\", ")
    try inRepository([
      "project.yml": probe, ".gitignore": "dd/\n*.xcodeproj/\n", "one-gate.json": described(silent),
      "between.sh": """
      "$@" 2>&1 | while IFS= read -r line; do
        printf '%s\\n' "$line"
        case $line in *"hangs() started"*) : >dd/hangs ;; esac
      done
      """,
      "Tests/Tests.swift":
        "import Foundation\nimport Testing\n\n@Test func hangs() { Thread.sleep(forTimeInterval: 600) }\n",
    ]) { folder in
      try run(
        ["xcodegen", "generate", "--quiet"], in: folder, output: .ofThisProcess,
        errors: .ofThisProcess)
      let hung = try runsUntil("dd/hangs", in: folder)
      #expect(hung.end == .exited(1), "\(hung.log)")
      #expect(
        hung.log.contains(
          "printed nothing for 1 s after these lines, so it was ended as hung"),
        "\(hung.log)")
      #expect(
        hung.log.contains("no app of the run was running, so no stack was taken"),
        "\(hung.log)")
      #expect(
        hung.log.contains("\nthe tests started and not ended: hangs()"),
        "\(hung.log)")
    }
  }

  /// The tests of the process that was started again may all pass, and the crash is then in this one line alone.
  @Test func aRunThatXcodebuildStartedAgainAfterACrashIsRefusedThoughItPassed() throws {
    try inRepository([
      "project.yml": probe, ".gitignore": "dd/\n*.xcodeproj/\n/tools/\n",
      "one-gate.json": described(step("all")),
      "Tests/Tests.swift": "import Testing\n\n@Test func a() {}\n",
      "tools/xcodebuild": """
      #!/bin/sh
      for word; do
        case "$word" in
        *.xcresult) echo "Restarting after unexpected exit, crash, or test timeout; summary will include totals" ;;
        esac
      done
      exec "\(try programOnPath("xcodebuild"))" "$@"

      """,
    ]) { folder in
      try run(
        ["xcodegen", "generate", "--quiet"], in: folder, output: .ofThisProcess,
        errors: .ofThisProcess)
      try makeExecutable("\(folder)/tools/xcodebuild")
      let path = try #require(ProcessInfo.processInfo.environment["PATH"])
      let again = try attemptInOneLog(
        [try besideTheTests("one-gate"), "test", "p"], in: folder,
        environment: .ofThisProcess(adding: ["PATH": "\(folder)/tools:\(path)"]))
      #expect(again.end == .exited(1))
      #expect(
        again.log.contains(
          "xcodebuild ended with exit status 0, and it had started the tests' process again"),
        "\(again.log)")
    }
  }

  /// xcodebuild starts the app to list its tests, and a launch may hang there too, before any test runs.
  @Test func aListingOfXcodebuildThatFallsSilentIsEndedBeforeAnyTestRuns() throws {
    let silent = step("all").replacing(
      "\"step\": \"all\"", with: "\"step\": \"all\", \"stops-when-silent\": 1")
    try inRepository([
      "project.yml": probe, ".gitignore": "dd/\n*.xcodeproj/\n/tools/\n",
      "one-gate.json": described(silent),
      "Tests/Tests.swift": "import Testing\n\n@Test func a() {}\n",
      "tools/xcodebuild": """
      #!/bin/sh
      for word; do
        case "$word" in
        build-for-testing) echo "built" && exit ;;
        -enumerate-tests) : >tools/lists && exec sleep 900 ;;
        *.xcresult) mkdir "$word" && echo "the tests ran" && exit ;;
        esac
      done
      exec "\(try programOnPath("xcodebuild"))" "$@"

      """,
    ]) { folder in
      try run(
        ["xcodegen", "generate", "--quiet"], in: folder, output: .ofThisProcess,
        errors: .ofThisProcess)
      try makeExecutable("\(folder)/tools/xcodebuild")
      let path = try #require(ProcessInfo.processInfo.environment["PATH"])
      let hung = try attemptInOneLog(
        [try besideTheTests("interrupted-gate"), "steps-that-hang", "\(folder)/tools/lists"],
        in: folder, environment: .ofThisProcess(adding: ["PATH": "\(folder)/tools:\(path)"]),
        stoppingAfter: .seconds(secondsUntilATestGivesUp))
      #expect(hung.end == .exited(1))
      for said in [
        "printed nothing for 1 s after these lines, so it was ended as hung",
        "no app of the run was running, so no stack was taken",
      ] {
        #expect(hung.log.contains(said), "\(hung.log)")
      }
      #expect(!hung.log.contains("the tests ran"), "\(hung.log)")
    }
  }
#endif
