import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private func run(
  _ seconds: Int64, at began: Double, passed: Bool = true, commit: String? = nil,
  tests: [RunTimes.Test] = []
) -> RunTimes {
  RunTimes(
    began: Date(timeIntervalSince1970: began), commit: commit, on: "Linux, Swift 1",
    machine: "own, 4 cores", passed: passed, seconds: seconds,
    steps: [RunTimes.Step(name: "server/unit", seconds: seconds, passed: passed)],
    slowestTests: tests)
}

@Test func aTestsTimeIsReadOfTheLineThatEndsIt() throws {
  func read(_ line: String) -> String? {
    testTime(line[...]).map { "\($0.name) \($0.seconds)" }
  }
  #expect(read("✔ Test quick() passed after 0.011 seconds.") == "quick() 0.011")
  #expect(read("✘ Test slow() failed after 2.5 seconds with 1 issue.") == "slow() 2.5")
  #expect(read("✔ Test each(a:) with 3 test cases passed after 1.25 seconds.") == "each(a:) 1.25")
  #expect(
    read("Test Case '-[App.Tests testA]' passed (0.003 seconds).") == "-[App.Tests testA] 0.003")
  #expect(read("◇ Test quick() started.") == nil)
  #expect(read("✔ Test run with 3 tests in 1 suite passed after 0.011 seconds.") == nil)
}

@Test func aRunOfEveryStepKeepsItsTimesAndOneThatRanNoneKeepsNone() throws {
  try inRepository(["a": "1"]) { folder in
    let repository = try Repository(holding: folder)
    let part = Part("server") { (steps) throws(PartStopped) in
      try steps.step("unit") {
        _ = swiftTestsPassed("✔ Test quick() passed after 0.011 seconds.", counts: [1])
      }
      try steps.step("broken") { throw Refused("no") }
    }
    let timer = RunTimer()
    let status = RunTimer.$current.withValue(timer) {
      runGate([part], repository: folder, run: .all, say: { _ in })
    }
    let times = try #require(
      timer.times(
        commit: try repository.commitOfTheFiles(), on: "Linux, Swift 1", passed: status == 0))
    #expect(try times.commit == repository.commit("HEAD"))
    #expect(!times.passed)
    #expect(times.steps.map(\.name) == ["server/unit", "server/broken"])
    #expect(times.steps.map(\.passed) == [true, false])
    #expect(times.slowestTests.map(\.name) == ["quick()"])
    #expect(try RunTimes.read(times.line()).runs.map(\.steps) == [times.steps])

    #expect(RunTimer().times(commit: nil, on: "Linux, Swift 1", passed: true) == nil)
    try "2".write(toFile: "\(folder)/a", atomically: true, encoding: .utf8)
    #expect(try repository.commitOfTheFiles() == nil)
  }
}

/// A second run of a commit, as after one that failed, adds to what the first noted; another clone reads both.
@Test func theTimesOfEachRunOfACommitAreReadInAnotherClone() throws {
  try inRepository(["a": "1"]) { origin in
    let folder = URL(fileURLWithPath: origin).deletingLastPathComponent().path
    func cloned(_ name: String) throws -> Repository {
      try git(["clone", "--quiet", origin, "\(folder)/\(name)"], in: folder)
      for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
        try git(["config", key, value], in: "\(folder)/\(name)")
      }
      return try Repository(holding: "\(folder)/\(name)")
    }
    let here = try cloned("here")
    let commit = try #require(try here.commit("HEAD"))
    var said: [Line] = []
    try noteTimes(run(60, at: 100, passed: false, commit: commit), in: here) { said.append($0) }
    let slow = RunTimes.Test(name: "slow()", seconds: 30)
    try noteTimes(run(90, at: 200, commit: commit, tests: [slow]), in: here) { said.append($0) }
    #expect(said.count == 2)

    var lines: [String] = []
    try sayTimes(on: [.current], in: try cloned("there")) {
      if case .passed(let text) = $0 { lines.append(text) }
    }
    let all = lines.joined(separator: "\n")
    #expect(all.contains("Linux, own, 4 cores: the last 2 runs of every step"), "\(all)")
    #expect(all.contains("\(commit.prefix(12)) failed after 60 s"), "\(all)")
    #expect(all.contains("90 s, none before: server/unit"), "\(all)")
    #expect(all.contains("30.0 s: slow()"), "\(all)")

    // origin gone: the run is told of it, and is no failure of its own
    try git(["remote", "set-url", "origin", "\(folder)/gone"], in: here.root)
    said = []
    try noteTimes(run(80, at: 300, commit: commit), in: here) { said.append($0) }
    guard case .failed(let why)? = said.first else {
      Issue.record("nothing is said of times that origin did not take")
      return
    }
    #expect(why.contains("changes nothing of how it ended"))
  }
}

/// The test holds the turn until the step is seen to wait for it, and a minute goes by on the clock given as it lets go; the
/// step's own work takes five seconds of that clock.
@Test(arguments: [true, false])
func whatAStepWaitedForItsTurnIsToldBesideItsWorkAndIsNoneOfIt(passes: Bool) throws {
  try inRepository(["a": "1"]) { folder in
    let state = "\(folder)/.git"
    let turn = try takeTheLock("\(state)/turn")
    defer { close(turn) }
    let start = ContinuousClock.now
    @Sendable func isThere(_ file: String) -> Bool {
      FileManager.default.fileExists(atPath: "\(state)/\(file)")
    }
    let part = Part(
      "app", kinds: [], tools: [],
      clock: {
        start + .seconds(isThere("waited") ? 60 : 0) + .seconds(isThere("worked") ? 5 : 0)
      }
    ) { (steps) throws(PartStopped) in
      try steps.step("ui") {
        try whileHolding("\(state)/turn", what: "the kite's turn") { _ in
          if isThere("waited") { return }
          try? write(["waited": ""], in: state)
          flock(turn, LOCK_UN)
        } _: {
          try write(["worked": ""], in: state)
          if !passes { throw Refused("broke") }
        }
      }
    }
    var said: [Line] = []
    let timer = RunTimer()
    let status = RunTimer.$current.withValue(timer) {
      runGate([part], repository: folder, run: .all) { said.append($0) }
    }
    #expect(status == (passes ? 0 : 1))
    let wait = "after a wait of 60s for the kite's turn"
    #expect(
      said.contains(
        passes
          ? .passed("app: ui passed (5s, \(wait))")
          : .failed("app: ui failed after 5s, \(wait): broke")), "\(said)")
    let times = try #require(timer.times(commit: nil, on: "a kind", passed: passes))
    #expect(
      times.steps == [
        RunTimes.Step(
          name: "app/ui", seconds: 5, passed: passes,
          waits: [RunTimes.Wait(what: "the kite's turn", seconds: 60)])
      ])
    #expect(try RunTimes.read(times.line()).runs.map(\.steps) == [times.steps])
  }
}

/// What one-gate reads says before it runs them all: of the newest run that passed, not of one that failed, which may have
/// stopped at its first step.
@Test func theLastRunThatPassedSaysHowLongTheNextTakes() {
  #expect(
    saidOfTheLastRunThatPassed(of: [run(20, at: 3), run(10, at: 1), run(1, at: 4, passed: false)])
      == "untraced, the last run of them all that passed took 20 s, begun at 1970-01-01T00:00:03Z (Linux, Swift 1; own, "
      + "4 cores)")
  #expect(
    saidOfTheLastRunThatPassed(of: [run(1, at: 4, passed: false)]).hasPrefix(
      "how long that takes is not known"))
}

/// The slowest twenty of a step are kept with how many more there were, whatever a project has.
@Test func aStepsWaitsAndItsSlowestSuitesAreToldWithItsTime() {
  let suites = Dictionary(uniqueKeysWithValues: (1...1000).map { ("Kite/Suite\($0)", Double($0)) })
  let kept = SlowestSuites(of: suites)
  #expect(kept.slowest.count == 20)
  #expect(kept.leftOut == 980)
  let step = RunTimes.Step(
    name: "app/ui", seconds: 340, passed: true,
    waits: [RunTimes.Wait(what: "the kite's turn", seconds: 2669)], suites: kept)
  let said = timesSaid(
    of: [
      RunTimes(
        began: Date(timeIntervalSince1970: 1), commit: nil, on: "macOS, Swift 1",
        machine: "own, 4 cores", passed: true, seconds: 3009, steps: [step], slowestTests: [])
    ], on: "a kind")
  #expect(
    said.contains(
      "    340 s, none before: app/ui, after a wait of 2669s for the kite's turn"), "\(said)")
  let suitesSaid = said.drop { !$0.contains("slowest suites") }
  #expect(
    suitesSaid.prefix(2) == [
      "  the slowest suites of app/ui, each with the time of its tests, 980 faster ones left out",
      "    1000.0 s: Kite/Suite1000",
    ], "\(said)")
  #expect(suitesSaid.count == 21)
}

/// As a OneGate before the waits and the suites noted them: a wait may be in them, so no step's work is compared with them,
/// and a run that waited for nothing is told from them, once it was written down too.
@Test func theTimesOfAnOlderOneGateAreReadStillAndSaidToHoldTheirWaits() throws {
  func anOlder(_ seconds: Int64, at began: Double) throws -> RunTimes {
    let line =
      #"{"began": "\#(Date(timeIntervalSince1970: began).formatted(.iso8601))", "on": "Linux, Swift 1", "#
      + #""machine": "own, 4 cores", "passed": true, "seconds": \#(seconds), "slowestTests": [], "#
      + #""steps": [{"name": "server/unit", "seconds": \#(seconds), "passed": true}]}"#
    return try #require(RunTimes.read(line).runs.first)
  }
  let left =
    ", but of none that a OneGate kept which counted a step's wait for its turn in its time"
  let kept = try #require(RunTimes.read(run(10, at: 3).line()).runs.first)
  let said = timesSaid(
    of: [try anOlder(3009, at: 1), try anOlder(3010, at: 2), kept, run(11, at: 4)], on: "a kind")
  #expect(said.contains("    11 s, 10 s before: server/unit"), "\(said)")
  #expect(said.contains { $0.hasSuffix(left) }, "\(said)")
  let none = timesSaid(of: [kept, run(11, at: 4)], on: "a kind")
  #expect(!none.contains { $0.hasSuffix(left) }, "\(none)")
  let newest = timesSaid(of: [kept, try anOlder(3011, at: 5)], on: "a kind")
  #expect(
    newest.contains(
      "    3011 s, 10 s before: server/unit, what it waited for its turn counted in, if it did"),
    "\(newest)")
}

@Test func aStepIsComparedWithTheMiddleOfThePassesBefore() {
  let said = timesSaid(
    of: [
      run(50, at: 5), run(10, at: 1), run(20, at: 2), run(30, at: 3), run(9, at: 4, passed: false),
    ],
    on: "a kind")
  #expect(said.contains("    50 s, 20 s before: server/unit"), "\(said)")
}

/// A run whose steps `steps` name and count, each by `(name, tests)`, all of one time.
private func runCounting(
  _ seconds: Int64, at began: Double, passed: Bool = true, _ steps: (String, RunTimes.Tests?)...
) -> RunTimes {
  RunTimes(
    began: Date(timeIntervalSince1970: began), commit: nil, on: "Linux, Swift 1",
    machine: "own, 4 cores", passed: passed, seconds: seconds,
    steps: steps.map { RunTimes.Step(name: $0.0, seconds: seconds, passed: passed, tests: $0.1) },
    slowestTests: [])
}

/// As a OneGate before the counts of tests kept them wrote them, with the waits and the suites: such a step is read still, with
/// no count.
@Test func theTimesOfAOneGateBeforeTheCountsOfTestsAreReadWithNoCount() throws {
  let line =
    #"{"began": "1970-01-01T00:00:01Z", "on": "Linux, Swift 1", "machine": "own, 4 cores", "passed": true, "#
    + #""seconds": 10, "slowestTests": [], "steps": [{"name": "server/unit", "passed": true, "seconds": 10, "#
    + #""suites": null, "waits": []}]}"#
  let read = RunTimes.read(line)
  #expect(read.leftOut == 0)
  #expect(read.runs.first?.steps.first?.tests == nil)
  #expect(!timesSaid(of: read.runs, on: "a kind").contains { $0.contains("tests") })
}

@Test func aStepsCountOfTestsIsKeptInItsLineAndReadBack() throws {
  let steps = [
    RunTimes.Step(
      name: "server/unit", seconds: 10, passed: true, tests: RunTimes.Tests(ran: 124, skipped: 3)),
    // one that counted none writes no key, as a OneGate that knew of none wrote none
    RunTimes.Step(name: "server/build", seconds: 10, passed: true),
  ]
  let counted = RunTimes(
    began: Date(timeIntervalSince1970: 1), commit: nil, on: "Linux, Swift 1",
    machine: "own, 4 cores",
    passed: true, seconds: 10, steps: steps, slowestTests: [])
  let line = try counted.line()
  #expect(
    line.contains(
      #"{"name":"server/unit","passed":true,"seconds":10,"tests":{"ran":124,"skipped":3},"waits":[]}"#
    ),
    "\(line)")
  #expect(
    line.contains(#"{"name":"server/build","passed":true,"seconds":10,"waits":[]}"#), "\(line)")
  #expect(RunTimes.read(line).runs == [counted])
}

/// Each run's line says how many tests its steps ran, the skipped among them, where any step counted them; a run whose steps
/// counted none, as every run a OneGate before the counts kept, says no count.
@Test func aRunSaysHowManyTestsItsStepsRanAndOneWhoseStepsCountedNoneSaysNoCount() {
  let lines = timesSaid(
    of: [
      runCounting(
        60, at: 1, ("server/unit", RunTimes.Tests(ran: 124, skipped: 3)),
        ("app/ui", RunTimes.Tests(ran: 313, skipped: 0)), ("server/build", nil)),
      runCounting(61, at: 2, ("server/unit", nil), ("app/ui", nil)),
      runCounting(62, at: 3, ("server/unit", RunTimes.Tests(ran: 124, skipped: 0))),
    ], on: "a kind")
  #expect(
    lines[1].hasSuffix("passed after 60 s, Linux, Swift 1, 437 tests (3 skipped)"), "\(lines)")
  #expect(lines[2].hasSuffix("passed after 61 s, Linux, Swift 1"), "\(lines)")
  #expect(lines[3].hasSuffix("passed after 62 s, Linux, Swift 1, 124 tests"), "\(lines)")
}

/// The newest run's step says how many tests it ran and how many that step ran the last time it passed before, where each
/// counted them; where it counted none, or the ones before kept no count, nothing is said of tests. The count before is that
/// of one step before, the newest that passed, not a middle, as a count that changes is what is looked for.
@Test func aStepSaysHowManyTestsItRanAndHowManyTheOneBeforeItRan() {
  let unit = "server/unit"
  let said = timesSaid(
    of: [
      runCounting(10, at: 1, (unit, RunTimes.Tests(ran: 100, skipped: 1))),
      runCounting(10, at: 2, (unit, RunTimes.Tests(ran: 150, skipped: 2))),
      runCounting(10, at: 3, (unit, RunTimes.Tests(ran: 124, skipped: 3))),
    ], on: "a kind")
  #expect(
    said.contains("    10 s, 10 s before: server/unit (124 tests, 3 skipped; 150 before)"),
    "\(said)")
  let noSkipped = timesSaid(
    of: [
      runCounting(10, at: 1, (unit, RunTimes.Tests(ran: 100, skipped: 1))),
      runCounting(10, at: 2, (unit, RunTimes.Tests(ran: 124, skipped: 0))),
    ], on: "a kind")
  #expect(
    noSkipped.contains("    10 s, 10 s before: server/unit (124 tests; 100 before)"), "\(noSkipped)"
  )
  // the ones before kept no count, as a OneGate before these, or failed
  for (second, line) in [
    (runCounting(10, at: 1, (unit, nil)), "    10 s, 10 s before: server/unit (124 tests)"),
    (
      runCounting(10, at: 1, passed: false, (unit, RunTimes.Tests(ran: 12, skipped: 0))),
      "    10 s, none before: server/unit (124 tests)"
    ),
  ] {
    let said = timesSaid(
      of: [second, runCounting(10, at: 2, (unit, RunTimes.Tests(ran: 124, skipped: 0)))],
      on: "a kind")
    #expect(said.contains(line), "\(said)")
  }
  // a step that counted none says no count, whatever the ones before counted; its seconds are compared still
  let countedNone = timesSaid(
    of: [
      runCounting(10, at: 1, (unit, RunTimes.Tests(ran: 100, skipped: 0))),
      runCounting(10, at: 2, passed: false, (unit, nil)),
    ], on: "a kind"
  ).filter { $0.hasPrefix("    ") }
  #expect(countedNone == ["    10 s, 10 s before: server/unit, which failed"], "\(countedNone)")
}

/// A run of 10 s that began at `began`, whose end as a whole and whose steps' ends are each given as they are: a run that failed
/// may hold a step that passed, and one that passed a step that failed.
private func runOf(_ began: Double, passed: Bool, _ steps: RunTimes.Step...) -> RunTimes {
  RunTimes(
    began: Date(timeIntervalSince1970: began), commit: nil, on: "Linux, Swift 1",
    machine: "own, 4 cores", passed: passed, seconds: 10, steps: steps, slowestTests: [])
}

/// The one before is the last time that step passed, in whichever run: the count is taken from the steps that passed before by
/// their own end, as each one's time is compared with those, and not by the end of their runs. So a step that passed in a run
/// that failed is one before, and one that failed in a run that passed is passed over for the count.
@Test func aStepsCountBeforeIsThatOfTheLastTimeTheStepPassedWhateverItsRunCameTo() {
  func step(_ name: String, passed: Bool = true, ran: Int? = nil) -> RunTimes.Step {
    RunTimes.Step(
      name: name, seconds: 10, passed: passed,
      tests: ran.map { RunTimes.Tests(ran: $0, skipped: 0) })
  }
  let said = timesSaid(
    of: [
      runOf(1, passed: true, step("server/unit", ran: 100), step("server/ui", ran: 20)),
      // the run failed as its server/ui did; its server/unit passed, and is the last of its name that did
      runOf(2, passed: false, step("server/unit", ran: 150), step("server/ui", passed: false)),
      runOf(3, passed: true, step("server/unit", ran: 124), step("server/ui", ran: 20)),
    ], on: "a kind")
  #expect(said.contains("    10 s, 10 s before: server/unit (124 tests; 150 before)"), "\(said)")
  #expect(said.contains("    10 s, 10 s before: server/ui (20 tests; 20 before)"), "\(said)")
}

/// What a step's runner counted is kept with the step's time, as its suites are; a step that counted none keeps none, and one
/// that counted them and failed after keeps them.
@Test func theTestsAStepRanAreKeptWithItsTime() throws {
  try inRepository(["a": "1"]) { folder in
    let part = Part("server") { (steps) throws(PartStopped) in
      try steps.step("unit") { TimeOfAStep.current?.ran(tests: 124, skipped: 3) }
      try steps.step("build") {}
      try steps.step("broken") {
        TimeOfAStep.current?.ran(tests: 12, skipped: 0)
        throw Refused("no")
      }
    }
    let timer = RunTimer()
    let status = RunTimer.$current.withValue(timer) {
      runGate([part], repository: folder, run: .all, say: { _ in })
    }
    #expect(status == 1)
    let times = try #require(timer.times(commit: nil, on: "Linux, Swift 1", passed: false))
    #expect(
      times.steps.map(\.tests) == [
        RunTimes.Tests(ran: 124, skipped: 3), nil, RunTimes.Tests(ran: 12, skipped: 0),
      ],
      "\(times.steps)")
    #expect(try RunTimes.read(times.line()).runs.map(\.steps) == [times.steps])
    let said = timesSaid(of: [times], on: "a kind")
    #expect(said.contains { $0.hasSuffix(", Linux, Swift 1, 136 tests (3 skipped)") }, "\(said)")
    #expect(said.contains { $0.hasSuffix(": server/unit (124 tests, 3 skipped)") }, "\(said)")
    #expect(said.contains { $0.hasSuffix(": server/broken (12 tests), which failed") }, "\(said)")
    #expect(said.contains { $0.hasSuffix(": server/build") }, "\(said)")
  }
}

/// Runs the gate `folder`'s one-gate.json describes, every step, with its times kept; nil where no step ran.
private func timesOfTheGate(in folder: String) throws -> (
  status: Int32, said: [String], times: RunTimes?
) {
  let made = try description(
    reading: Data(contentsOf: URL(fileURLWithPath: "\(folder)/\(descriptionFile)")),
    files: try Repository(holding: folder).files())
  var said: [String] = []
  let timer = RunTimer()
  let status = RunTimer.$current.withValue(timer) {
    runGate(made.gateParts(), repository: folder, run: .all) { said.append("\($0)") }
  }
  return (status, said, timer.times(commit: nil, on: "Linux, Swift 1", passed: status == 0))
}

/// The tests of the steps, as `steps` names them and their counts, in the order they ran.
private func testsOfSteps(_ times: RunTimes?, named names: [String]) -> [RunTimes.Tests?] {
  names.map { name in times?.steps.first { $0.name == name }?.tests }
}

/// Each runner of tests counts what it ran where it says so, the skipped among them, and the count is kept with the step's time.
@Test func aSwiftTestsCountIsKeptWithItsStepsTime() throws {
  try inRepository([
    ".gitignore": ".build/\n",
    "Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(
      name: "Kite", targets: [.testTarget(name: "KiteTests"), .testTarget(name: "OtherTests")])
    """,
    "Tests/KiteTests/KiteTests.swift":
      "import Testing\n\n@Test func flies() {}\n@Test(.disabled(\"later\")) func waits() {}\n",
    "Tests/OtherTests/OtherTests.swift": "import Testing\n\n@Test func other() {}\n",
    "one-gate.json": """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"], "fix": "mend the errors"}],
      "steps": [{"step": "unit", "stops-when-silent": 60, "swift-test": {"package": ".", "targets": ["KiteTests"]}, "reads": ["Package.swift", "Tests"]},
        {"step": "none-skipped", "stops-when-silent": 60, "swift-test": {"package": ".", "targets": ["OtherTests"]}, "reads": ["Package.swift", "Tests"]}]}]}
    """,
  ]) { folder in
    let (status, said, times) = try timesOfTheGate(in: folder)
    #expect(status == 0, "\(said)")
    #expect(
      said.contains {
        $0.contains(
          "unit: 2 tests ran, as swift test list lists them, 1 of them skipped: KiteTests.waits() (the reason given: later)"
        )
      }, "\(said)")
    #expect(
      said.contains { $0.contains("none-skipped: 1 tests ran, as swift test list lists them") },
      "\(said)")
    // the list of the tests is a check, which counts none
    #expect(
      testsOfSteps(times, named: ["p/test-list", "p/unit", "p/none-skipped"])
        == [nil, RunTimes.Tests(ran: 2, skipped: 1), RunTimes.Tests(ran: 1, skipped: 0)], "\(said)")
  }
}

@Test func aNodesTestsCountIsKeptWithItsStepsTime() throws {
  try inRepository([
    "web/a.test.ts":
      "import { test } from 'node:test';\ntest('one', () => {});\ntest('away', { skip: 'no server' }, () => {});\n",
    "one-gate.json": """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "steps": [{"step": "web", "node-test": {"among": ["web"]}, "reads": ["web"]}]}]}
    """,
  ]) { folder in
    let (status, said, times) = try timesOfTheGate(in: folder)
    #expect(status == 0, "\(said)")
    #expect(
      said.contains { $0.contains("web: 2 tests of 1 files ran, 1 of them skipped") }, "\(said)")
    #expect(
      testsOfSteps(times, named: ["p/web"]) == [RunTimes.Tests(ran: 2, skipped: 1)], "\(said)")
  }
}

#if os(Linux)  // as the acceptance test of it: Gradle is on the Linux machines alone
  /// A step that passed counts none skipped, as a report that holds one is refused; one refused before it counted keeps none.
  @Test func aGradleTestsCountIsKeptWithItsStepsTime() throws {
    let gradlew = """
      #!/bin/sh
      mkdir -p app/build/test-results/test
      cp report app/build/test-results/test/TEST-a.xml

      """
    func report(_ tests: Int, skipped: Int) -> String {
      "<testsuite name=\"A\" tests=\"\(tests)\" skipped=\"\(skipped)\" failures=\"0\" errors=\"0\"></testsuite>\n"
    }
    try inRepository([
      "sdk/gradlew": gradlew, "sdk/report": report(2, skipped: 0), ".gitignore": "build/\n",
      "sdk/app/src/test/ATest.kt": "@Test fun a() {}\n",
      "sdk/app/src/test/BTest.java": "class BTest {\n  @Test\n  public void b() {}\n}\n",
      "one-gate.json": """
      {"systems": ["linux", "macOS"], "parts": [{"part": "p",
        "steps": [{"step": "unit", "gradle-test": {"project": "sdk", "task": ":app:test", "sources": ["sdk/app/src/test"]}, "reads": ["sdk"]}]}]}
      """,
    ]) { folder in
      try makeExecutable("\(folder)/sdk/gradlew")
      let (status, said, times) = try timesOfTheGate(in: folder)
      #expect(status == 0, "\(said)")
      #expect(
        said.contains { $0.contains("unit: 2 tests ran, as sdk/app/src/test declare") }, "\(said)")
      #expect(
        testsOfSteps(times, named: ["p/unit"]) == [RunTimes.Tests(ran: 2, skipped: 0)], "\(said)")
      try write(["sdk/report": report(2, skipped: 1)], in: folder)
      let (failed, saidOfFailure, timesOfFailure) = try timesOfTheGate(in: folder)
      #expect(failed == 1, "\(saidOfFailure)")
      #expect(saidOfFailure.contains { $0.contains("1 skipped") }, "\(saidOfFailure)")
      #expect(testsOfSteps(timesOfFailure, named: ["p/unit"]) == [nil], "\(saidOfFailure)")
    }
  }
#endif

@Test func aStepCheckedWithSwiftTestsPassedKeepsItsTestsTimes() throws {
  try inRepository(["a": "1"]) { folder in
    let repository = try Repository(holding: folder)
    let output = """
      ✔ Test quick() passed after 0.011 seconds.
      ✔ Test run with 1 test in 1 suite passed after 0.011 seconds.
      """
    let part = Part("server") { (steps) throws(PartStopped) in
      try steps.step("unit") {
        guard swiftTestsPassed(output, counts: [1]) else { throw Refused("no") }
      }
    }
    let timer = RunTimer()
    let status = RunTimer.$current.withValue(timer) {
      runGate([part], repository: folder, run: .all, say: { _ in })
    }
    let times = try #require(
      timer.times(
        commit: try repository.commitOfTheFiles(), on: "Linux, Swift 1", passed: status == 0))
    #expect(times.slowestTests.map(\.name) == ["quick()"])
  }
}

@Test func aStepRunningXCTestThroughPassingKeepsItsTestsTimes() throws {
  try inRepository(["a": "1"]) { folder in
    let repository = try Repository(holding: folder)
    let part = Part("app") { (steps) throws(PartStopped) in
      try steps.step("ui") {
        try passing(
          ["sh", "-c", "printf \"Test Case '-[App.Tests testA]' passed (1.500 seconds).\\n\""],
          fix: "mend")
      }
    }
    let timer = RunTimer()
    let status = RunTimer.$current.withValue(timer) {
      runGate([part], repository: folder, run: .all, say: { _ in })
    }
    let times = try #require(
      timer.times(
        commit: try repository.commitOfTheFiles(), on: "macOS, Swift 1", passed: status == 0))
    #expect(times.slowestTests.map(\.name) == ["-[App.Tests testA]"])
  }
}

@Test func aRunWhoseFilesChangedWhileItRanNotesNoTimesOnHEAD() throws {
  try inRepository([
    "a": "1\n",
    ".gitignore": ".build/\n",
  ]) { folder in
    let origin = "\(folder)/../origin"
    try git(["init", "--quiet", "--bare", origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    // a commit origin does not hold is refused for its message before any step runs
    try git(["push", "--quiet", "origin", "main"], in: folder)
    for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
      try git(["config", key, value], in: folder)
    }
    let part = Part("p") { (steps) throws(PartStopped) in
      try steps.step("dirty") {
        try "changed".write(toFile: "\(folder)/dirty", atomically: true, encoding: .utf8)
      }
    }
    let status = gateRun(
      ["test", "--all", "--note"], on: [.current], repository: folder, inAContainer: true,
      say: { _ in }
    ) { [part] }
    #expect(status == 1)
    #expect(FileManager.default.fileExists(atPath: "\(folder)/dirty"), "the step did not run")
    let repository = try Repository(holding: folder)
    let head = try #require(try repository.commit("HEAD"))
    try repository.fetchNotes([timesFolder])
    #expect(try repository.note(of: head, in: timesRef(of: .current)) == nil)
  }
}

/// What is asked of git once every step has ended, for how long each took and for whether the pass has a note, is no part
/// of how they ended: here no question has an answer any more, as the last step took the repository away.
@Test func aGitThatGivesNoAnswerAfterTheStepsFailsNoRunThatPassed() throws {
  try inRepository(["a": "1\n", ".gitignore": ".build/\n"]) { folder in
    let origin = "\(folder)/../origin"
    try git(["init", "--quiet", "--bare", origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    try git(["push", "--quiet", "origin", "main"], in: folder)
    let part = Part("p") { (steps) throws(PartStopped) in
      try steps.step("last") {
        try FileManager.default.moveItem(
          atPath: "\(folder)/.git", toPath: "\(folder)/../git-that-was")
      }
    }
    var lines: [Line] = []
    let status = gateRun(
      ["test", "--all", "--note"], on: [.current], repository: folder, inAContainer: true,
      say: { lines.append($0) }
    ) { [part] }
    #expect(status == doneWithNoNote, "\(lines)")
    for said in [
      "gate: the pass is recorded for no tree, as recording it failed: ",
      "gate: how long each step took is kept nowhere, which changes nothing of how the run ended: ",
      "gate: every step passed, but the record of it cannot be read, so origin has no note of it",
    ] { #expect("\(lines)".contains(said), "\(lines)") }
  }
}

/// The files met the standard, whatever git answers when that is to be recorded.
@Test func aStandardThatIsMetAndCannotBeRecordedIsMet() throws {
  try inRepository(["a": "1\n"]) { folder in
    var said: [Line] = []
    let status = gateRun(
      ["standard"], on: [.current], repository: folder,
      say: {
        said.append($0)
        guard "\($0)".contains("gate: the files meet the standard") else { return }
        try? FileManager.default.moveItem(
          atPath: "\(folder)/.git", toPath: "\(folder)/../git-that-was")
      }
    ) { [] }
    #expect(status == 0, "\(said)")
    #expect(
      "\(said)".contains(
        "gate: that the files meet the standard is not recorded, so it is checked again: "),
      "\(said)")
  }
}

/// A pass that has no note is told, and where git does not answer for that it is no failure of the run.
@Test func whetherAPassHasANoteThatGitDoesNotAnswerFailsNothing() throws {
  var said: [Line] = []
  let gone = try inRepository(["a": "1\n"]) { try Repository(holding: $0) }
  try sayWhereThePassHasNoNote(["p"], on: "a", in: gone) { said.append($0) }
  #expect(
    "\(said)".contains(
      "gate: whether this pass has a note, which one-gate passed reads, is not known: "),
    "\(said)")
}

@Test func aTestsLineWithPassedAfterInItsDisplayNameOrASuitesOrIssuesLineIsReadRight() {
  func read(_ line: String) -> String? {
    testTime(line[...]).map { "\($0.name) \($0.seconds)" }
  }
  #expect(
    read("✘ Test \"it passed after a retry\" failed after 2.500 seconds with 1 issue.")
      == "\"it passed after a retry\" 2.5")
  #expect(
    testsStartedAndNotEnded(
      """
      ◇ Test "it passed after a retry" started.
      ✘ Test "it passed after a retry" failed after 2.500 seconds with 1 issue.
      """) == [])
  #expect(
    read("✘ Test \"foo() passed after bar\" failed after 2.500 seconds with 1 issue.")
      == "\"foo() passed after bar\" 2.5")
  #expect(read("✔ Suite \"My Test Suite\" passed after 0.500 seconds.") == nil)
  #expect(
    read(
      "✘ Test check() recorded an issue at T.swift:1:1: Expectation failed: read(\"✔ Test a() passed after 0.011 seconds.\") → nil"
    ) == nil)
  #expect(read("✘ Test slow() skipped: \"timed out after 12.5 seconds\"") == nil)
  #expect(read("✘ Test \"waits (5.0 seconds)\" skipped.") == nil)
}

/// Such a line is another OneGate's, or half of one, and how many are left out is said before the times.
@Test func theLinesOfTimesThatAreNotReadAreCounted() throws {
  try inRepository(["a": "1"]) { folder in
    let repository = try Repository(holding: folder)
    let file = try RunTimes.file(in: repository)
    try write(
      [(file as NSString).lastPathComponent: "{}\n\(try run(10, at: 3).line())\n{\"beg"],
      in: folderHolding(file))
    var said: [Line] = []
    try sayTimes(on: [.current], in: repository) { said.append($0) }
    #expect(
      said.contains {
        "\($0)".contains("gate: 2 of the lines that hold a run")
      },
      "\(said)")
    // and a file that is there and is not read is not taken for a clone with no times
    try FileManager.default.removeItem(atPath: file)
    try write(["file": ""], in: file)
    #expect(throws: NotRead.self) { try sayTimes(on: [.current], in: repository) { _ in } }
  }
}
