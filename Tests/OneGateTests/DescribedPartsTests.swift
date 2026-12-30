import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private func described(_ steps: String, checks: String = "") -> String {
  "{\"systems\": [\"linux\", \"macOS\"], \"parts\": [{\"part\": \"p\""
    + (checks.isEmpty ? "" : ", \"checks\": [\(checks)]")
    + (steps.isEmpty ? "" : ", \"steps\": [\(steps)]") + "}]}\n"
}

private func run(
  _ folder: String, _ run: Run = .changed, clock: @escaping ClockOfBounds = { .now }
) throws -> (status: Int32, said: [Line]) {
  let repository = try Repository(holding: folder)
  let made = try description(
    reading: try Data(contentsOf: URL(fileURLWithPath: "\(folder)/\(descriptionFile)")),
    files: try repository.files())
  var said: [Line] = []
  let status = runGate(made.gateParts(clock: clock), repository: folder, run: run) {
    said.append($0)
  }
  return (status, said)
}

/// The lines of the part's own entries as `withoutTheMachine` gives them, without the seconds and the file each
/// failure's output is kept in.
private func entries(_ said: [Line]) -> [String] {
  said.map { line in
    switch line {
    case .passed(let text), .failed(let text): text
    }
  }.filter { $0.hasPrefix("p: ") }.map {
    withoutTheMachine($0).replacing(#/ \(0s\)| after 0s/#, with: "")
      .replacing(#/all it printed: \S+\n/#, with: "")
  }
}

private func entriesSaid(
  in folder: String, clock: @escaping ClockOfBounds = { .now }
) throws -> [String] {
  entries(try run(folder, clock: clock).said)
}

/// A step that appends its name to the file `ran`, which git ignores.
private func step(_ name: String, _ more: String = "\"reads\": [\"a\"]") -> String {
  "{\"step\": \"\(name)\", \"run\": [\"sh\", \"-c\", \"echo \(name) >> ran\"], \(more), \"fix\": \"mend \(name)\"}"
}

private func ran(in folder: String) -> [String] {
  ((try? String(contentsOfFile: "\(folder)/ran", encoding: .utf8)) ?? "").split(separator: "\n")
    .map(String.init)
}

@Test func aStepRunsAgainForItsFilesAndItsOwnEntryAndForNoOtherEntry() throws {
  let first = described([step("one"), step("two", "\"reads\": [\"b\"]")].joined(separator: ","))
  try inRepository(["a": "1", "b": "1", ".gitignore": "ran\n", descriptionFile: first]) { folder in
    #expect(try run(folder).status == 0)
    #expect(ran(in: folder) == ["one", "two"])
    // the second step's reason and words: the first's entry is as it was
    let second = described(
      [
        step("one"),
        step("two", "\"why\": \"c\", \"environment\": {\"A\": \"1\"}, \"reads\": [\"b\"]"),
      ].joined(
        separator: ","))
    try write([descriptionFile: second], in: folder)
    let said = try entriesSaid(in: folder)
    #expect(
      said.first == "p: one skipped: it passed for the files it reads, by OneGate \(oneGateVersion)"
    )
    #expect(ran(in: folder) == ["one", "two", "two"])
    try write(["a": "2"], in: folder)
    _ = try run(folder)
    #expect(ran(in: folder) == ["one", "two", "two", "one"])
  }
}

/// Each fails or passes at once, as either end is recorded. A `"swift-test"`, which builds a package first, is held by
/// `aSwiftTestThatHangsIsRefusedWithTheFunctionsItsThreadsStoodIn`.
@Test func aStepIsRecordedUnderItsOwnKind() throws {
  let plant = #""plant": {"kotlin-package": "a", "folder": "sdk/src"}"#
  let kinds: [KindOfAStep: String] = [
    .run: #""run": ["true"], "fix": "f""#,
    .refuseLines: #""refuse-lines": {"pattern": "x", "among": ["sdk"]}, "fix": "f""#,
    .nodeTest: #""node-test": {"among": ["web"]}"#,
    .gradleTest: #""gradle-test": {"project": "sdk", "task": "test", "sources": ["sdk/src"]}"#,
    .gradleDetekt: #""gradle-detekt": {"project": "sdk", "task": "detekt", \#(plant)}"#,
    .detekt:
      #""detekt": {"source-sets": [["sdk/src"]], "jvm-target": {"version": "17", "file": "sdk/A", "holds": "17"}, "jars": [{"url": "https://example.org/a.jar", "sha256": "00", "file": "sdk/A", "holds": "18"}], \#(plant)}"#,
    .xcodebuildTest:
      #""xcodebuild-test": {"project": "A.xcodeproj", "scheme": "A", "destination": "platform=macOS", "derived-data": "d"}"#,
  ]
  // what OneGate starts for one beside Swift, whose version its pass is of
  let tool: [KindOfAStep: String] = [
    .nodeTest: "p/node-test's node", .gradleTest: "p/gradle-test's java",
    .gradleDetekt: "p/gradle-detekt's java", .detekt: "p/detekt's java",
    .xcodebuildTest: "p/xcodebuild-test's Xcode",
  ]
  #expect(Set(kinds.keys).union([.swiftTest]) == Set(KindOfAStep.allCases))
  let steps = kinds.map { kind, entry in
    "{\"step\": \"\(kind.rawValue)\", \"reads\": [\"sdk\", \"web\", \"A.xcodeproj\"], \(entry)}"
  }
  try inRepository([
    "sdk/gradlew": "", "sdk/A": "18", "sdk/src/A.kt": "@Test fun a() {}\n",
    "web/a.test.js": "throw new Error('planted')\n", "A.xcodeproj/project.pbxproj": "",
    descriptionFile: described(steps.joined(separator: ", ")).replacing("\"linux\", ", with: ""),
  ]) { folder in
    let said = try run(folder).said
    for kind in kinds.keys {
      let record = "\(folder)/.git/gate-records/steps/p/\(kind.rawValue)"
      let line = try #require(
        try? String(contentsOfFile: record, encoding: .utf8), "\(kind): \(said)")
      #expect(StepEnd(line: line)?.counts.kinds.keys.sorted() == [kind.rawValue], "\(line)")
      let tools = StepEnd(line: line)?.tools.map {
        $0.split(separator: " ").prefix(2).joined(separator: " ")
      }
      #expect(tools == tool[kind].map { [$0] } ?? [], "\(line)")
    }
  }
}

/// As Gradle's wrapper takes it, whatever `java` is on the PATH.
@Test func aGradleTestsPassIsOfTheJavaOfItsOwnJavaHome() throws {
  let step =
    #"{"step": "sdk", "gradle-test": {"project": "sdk", "task": "test", "sources": ["sdk/src"]}, "#
    + #""environment": {"JAVA_HOME": "FOLDER/jdk"}, "reads": ["sdk"]}"#
  try inRepository([
    "sdk/gradlew": "", "sdk/src/A.kt": "@Test fun a() {}\n",
    "jdk/bin/java": "#!/bin/sh\necho 'openjdk version \"99.0.1\" 2030-01-01' >&2\n",
  ]) { folder in
    try makeExecutable("\(folder)/jdk/bin/java")
    try write(
      [descriptionFile: described(step.replacing("FOLDER", with: folder))], in: folder)
    let said = try run(folder).said
    let record = "\(folder)/.git/gate-records/steps/p/sdk"
    let line = try #require(try? String(contentsOfFile: record, encoding: .utf8), "\(said)")
    #expect(StepEnd(line: line)?.tools == ["p/sdk's java 99.0.1"], "\(line)")
  }
}

/// The check does not run here, so nothing of its tool, which is not found here either, says whether the step's pass holds.
@Test func aCheckLeftToTheOtherSystemKeepsNoPassOfAStepFromServing() throws {
  let other: GateSystem = GateSystem.current == .linux ? .macOS : .linux
  let check =
    #"{"check": "sdk", "gradle-test": {"project": "sdk", "task": "test", "sources": ["sdk/src"]}, "#
    + #""environment": {"JAVA_HOME": "/no"}, "only-on": "\#(other.described)"}"#
  try inRepository([
    "a": "1", ".gitignore": "ran\n", "sdk/gradlew": "", "sdk/src/A.kt": "@Test fun a() {}\n",
    descriptionFile: described(step("one"), checks: check),
  ]) { folder in
    #expect(try run(folder).status == 0)
    let said = try entriesSaid(in: folder)
    #expect(
      said.contains(
        "p: skipped one, the whole part: of each, it passed for the files it reads, by OneGate \(oneGateVersion)"
      ),
      "\(said)")
    #expect(ran(in: folder) == ["one"])
  }
}

/// By way of another step too, and each check of the part, which stands before every step.
@Test func aStepIsRecordedWithTheKindsOfWhatItRestsOn() throws {
  let steps = [
    #"{"step": "made", "run": ["true"], "reads": ["a"], "fix": "f"}"#,
    #"{"step": "lines", "refuse-lines": {"pattern": "x", "among": ["a"]}, "reads": ["a"], "needs": ["made"], "fix": "f"}"#,
    #"{"step": "web", "node-test": {"among": ["web"]}, "reads": ["a", "web"], "needs": ["lines"]}"#,
  ].joined(separator: ", ")
  let check = #"{"check": "c", "run": ["true"], "fix": "f"}"#
  for checks in ["", check] {
    let steps =
      checks.isEmpty
      ? steps : steps.replacing(#", "needs": ["made"]"#, with: "")
    try inRepository([
      "a": "1", "web/a.test.js": "throw new Error('planted')\n",
      descriptionFile: described(steps, checks: checks),
    ]) { folder in
      _ = try run(folder)
      func kinds(_ step: String) throws -> [String]? {
        let record = "\(folder)/.git/gate-records/steps/p/\(step)"
        return StepEnd(line: try String(contentsOfFile: record, encoding: .utf8))?.counts.kinds.keys
          .sorted()
      }
      #expect(try kinds("made") == ["run"])
      #expect(try kinds("lines") == ["refuse-lines", "run"])
      #expect(try kinds("web") == ["node-test", "refuse-lines", "run"])
    }
  }
}

/// What the part's checks leave (a build) is what its steps run on.
@Test func aStepRunsAgainOnceACheckOfItsPartChanges() throws {
  func file(_ word: String) -> String {
    described(
      step("one"),
      checks: "{\"check\": \"build\", \"run\": [\"echo\", \"\(word)\"], \"fix\": \"mend it\"}")
  }
  try inRepository(["a": "1", ".gitignore": "ran\n", descriptionFile: file("x")]) { folder in
    _ = try run(folder)
    _ = try run(folder)
    #expect(ran(in: folder) == ["one"])
    try write([descriptionFile: file("y")], in: folder)
    _ = try run(folder)
    #expect(ran(in: folder) == ["one", "one"])
  }
}

/// What a check built of its files may be what the later one runs, which names its own alone.
@Test func aCheckIsRunAgainForWhatACheckBeforeItReads() throws {
  func check(_ name: String, reads: String) -> String {
    "{\"check\": \"\(name)\", \"run\": [\"true\"], \"reads\": [\"\(reads)\"], \"fix\": \"mend it\"}"
  }
  let part = try #require(
    try description(
      reading: Data(
        described(
          "",
          checks: [check("build", reads: "a"), check("rule", reads: "b")].joined(
            separator: ", ")
        ).utf8), files: ["a", "b"]
    ).parts.first)
  #expect(part.checks.map { part.paths(of: $0) } == [["a"], ["b", "a"]])
}

@Test func aCheckThatFailsReadingNoFileChangedSinceTheLastPassIsSaidToReadTooFew() throws {
  let check = #"{"check": "c", "run": ["sh", "-c", "! test -e b"], "reads": ["a"], "fix": "f"}"#
  try inRepository([
    "a": "1", ".gitignore": "ran\n", descriptionFile: described(step("one"), checks: check),
  ]) { folder in
    #expect(try run(folder, .all).status == 0)
    let last = String(try gitAnswer(["rev-parse", "HEAD"], in: folder).prefix(12))
    try write(["b": "1"], in: folder)
    try commit("b", in: folder)
    let said = entries(try run(folder, .all).said)
    #expect(
      said.first
        == "p: c reads none of the files changed since \(last), the last commit every step passed for, so each run of the "
        + "changed steps since may have skipped it with its part: when its failure comes from a file of those, add the "
        + "path the check reads to its reads", "\(said)")
  }
}

/// What a reader would else look for: why a build runs where no step does.
@Test func thePartSaysWhichCheckHasNotPassedWhereNoStepIsToRun() throws {
  let checks = [
    #"{"check": "build", "run": ["true"], "reads": ["a"], "fix": "f"}"#,
    #"{"check": "rule", "run": ["true"], "reads": ["b"], "fix": "f"}"#,
  ].joined(separator: ", ")
  try inRepository([
    "a": "1", "b": "1", ".gitignore": "ran\n", descriptionFile: described("", checks: checks),
  ]) { folder in
    // all of them, which their own lines say
    #expect(
      try entriesSaid(in: folder) == ["p: build passed", "p: rule passed", "p: passed build rule"])
    try write(["b": "2"], in: folder)
    #expect(
      try entriesSaid(in: folder) == [
        "p: runs, each check of it, as its check rule has not passed for the files read and for what \(descriptionFile) says",
        "p: build passed", "p: rule passed", "p: passed build rule",
      ])
  }
}

/// Each for its own reason; what is left to the other system is said as in a part that runs.
@Test func aPartSkippedWholeSaysWhyOfEachAndWhatIsLeft() throws {
  let other: GateSystem = GateSystem.current == .linux ? .macOS : .linux
  let steps = [
    step("one"), step("slow", "\"only-in-all\": true, \"reads\": [\"a\"]"),
    step("theirs", "\"only-on\": \"\(other.described)\", \"reads\": [\"a\"]"),
  ].joined(separator: ", ")
  try inRepository(["a": "1", ".gitignore": "ran\n", descriptionFile: described(steps)]) { folder in
    #expect(try run(folder).status == 0)
    let (_, said) = try run(folder)
    #expect(
      entries(said) == [
        "p: skipped one slow, the whole part: of one, it passed for the files it reads, by OneGate \(oneGateVersion); "
          + "of slow, it runs in one-gate test --all alone",
        "p: theirs not run here, as it is left to \(other.rawValue)",
      ])
    #expect(
      "\(String(describing: said.last))".contains("; left to \(other.rawValue): p/theirs"),
      "\(said)")
    #expect(ran(in: folder) == ["one"])
  }
}

/// No run of the changed steps runs the one step that reads the target, so the list's own pass is of what that step reads,
/// written or told by the manifest.
@Test(arguments: [
  #""reads": ["server/Tests/BTests", "server/Package.swift"]"#, #""reads-its-sources": true"#,
])
func aNewTestInATargetOfAStepOfTheRunOfAllAloneIsToldByTheRunOfTheChangedSteps(reads: String)
  throws
{
  let file = described(
    #"{"step": "a", "swift-test": {"package": "server", "targets": ["ATests"]}, "stops-after-each-test": 60, "reads": ["server/Tests/ATests", "server/Package.swift"]}, "#
      + #"{"step": "b", "swift-test": {"package": "server", "targets": ["BTests"], "suites": ["B"]}, "stops-after-each-test": 60, "only-in-all": true, "#
      + "\(reads)}",
    checks:
      #"{"check": "build", "run": ["swift", "build", "--build-tests"], "in": "server", "reads": ["server/Tests/ATests"], "fix": "f"}"#
  )
  func tests(_ name: String) -> String {
    "import Testing\n@Suite struct \(name) { @Test func a() {} }\n"
  }
  try inRepository([
    "server/Package.swift":
      "// swift-tools-version: 6.2\nimport PackageDescription\nlet package = Package(name: \"server\", "
      + "targets: [.testTarget(name: \"ATests\"), .testTarget(name: \"BTests\")])\n",
    "server/Tests/ATests/a.swift": tests("A"), "server/Tests/BTests/b.swift": tests("B"),
    ".gitignore": ".build/\nPackage.resolved\n", descriptionFile: file,
  ]) { folder in
    let first = try run(folder)
    try #require(first.status == 0, "\(first.said)")
    #expect(
      try entriesSaid(in: folder).first?.hasPrefix("p: skipped build a b test-list-server, ")
        == true)
    try write(["server/Tests/BTests/c.swift": tests("C")], in: folder)
    let (status, said) = try run(folder)
    #expect(status == 1)
    #expect(
      entries(said).contains {
        $0.contains("the suite C of BTests: 1 tests of the package server that no")
      },
      "\(said)")
  }
}

/// A target or a suite that no entry runs is refused by the list of the package's tests alone, and one entry less may leave
/// one so, though no file that another reads changed.
@Test func aPackagesTestsAreListedAgainOnceAnEntryThatRunsThemIsTakenOut() throws {
  func file(_ targets: [String]) -> String {
    described(
      targets.map {
        "{\"step\": \"\($0)\", \"swift-test\": {\"package\": \"server\", \"targets\": [\"\($0)\"]}, \"stops-after-each-test\": 60, \"reads\": [\"server\"]}"
      }.joined(separator: ", "),
      checks:
        #"{"check": "build", "run": ["swift", "build", "--build-tests"], "in": "server", "reads": ["server"], "fix": "f"}"#
    )
  }
  try inRepository([
    "server/Package.swift":
      "// swift-tools-version: 6.2\nimport PackageDescription\nlet package = Package(name: \"server\", "
      + "targets: [.testTarget(name: \"ATests\"), .testTarget(name: \"BTests\")])\n",
    "server/Tests/ATests/a.swift": "import Testing\n@Suite struct A { @Test func a() {} }\n",
    "server/Tests/BTests/b.swift": "import Testing\n@Suite struct B { @Test func b() {} }\n",
    ".gitignore": ".build/\nPackage.resolved\n", descriptionFile: file(["ATests", "BTests"]),
  ]) { folder in
    let first = try run(folder)
    try #require(first.status == 0, "\(first.said)")
    let second = try entriesSaid(in: folder)
    #expect(second.count == 1, "\(second)")
    #expect(
      second.first?.hasPrefix("p: skipped build ATests BTests test-list-server, ") == true,
      "\(second)")
    try write([descriptionFile: file(["ATests"])], in: folder)
    let (status, said) = try run(folder)
    #expect(status == 1)
    #expect(
      entries(said).contains { $0.contains("no \"swift-test\" of \(descriptionFile) runs") },
      "\(said)")
  }
}

/// The list is judged of the whole package, whichever build system it is read of.
@Test func aPackagesTestsAreListedAgainOnceAnEntryOfAnotherBuildSystemIsTakenOut() throws {
  func part(_ name: String, _ target: String, _ system: (words: String, key: String)) -> String {
    """
    {"part": "\(name)", "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"\(system.words)], "in": "server",
      "reads": ["server"], "fix": "f"}],
      "steps": [{"step": "\(target)", "swift-test": {"package": "server", "targets": ["\(target)"]\(system.key)}, "stops-after-each-test": 60, "reads": ["server"]}]}
    """
  }
  func file(_ parts: String...) -> String {
    "{\"systems\": [\"linux\", \"macOS\"], \"parts\": [\(parts.joined(separator: ",\n"))]}\n"
  }
  let byTheDefault = part("p", "ATests", ("", ""))
  let byNative = part(
    "q", "BTests", (#", "--build-system", "native""#, #", "build-system": "native""#))
  try inRepository([
    "server/Package.swift":
      "// swift-tools-version: 6.2\nimport PackageDescription\nlet package = Package(name: \"server\", "
      + "targets: [.testTarget(name: \"ATests\"), .testTarget(name: \"BTests\")])\n",
    "server/Tests/ATests/a.swift": "import Testing\n@Suite struct A { @Test func a() {} }\n",
    "server/Tests/BTests/b.swift": "import Testing\n@Suite struct B { @Test func b() {} }\n",
    ".gitignore": ".build/\nPackage.resolved\n", descriptionFile: file(byTheDefault, byNative),
  ]) { folder in
    let first = try run(folder)
    try #require(first.status == 0, "\(first.said)")
    let second = try entriesSaid(in: folder)
    #expect(
      second.first?.hasPrefix("p: skipped build ATests test-list-server, ") == true, "\(second)")
    try write([descriptionFile: file(byTheDefault)], in: folder)
    let (status, said) = try run(folder)
    #expect(status == 1)
    #expect(
      entries(said).contains {
        $0.contains("the target BTests: 1 tests of the package server that no \"swift-test\" of ")
      }, "\(said)")
  }
}

@Test func aStepWhoseNeedFailedIsNotRunAndFailsThePart() throws {
  let failing =
    "{\"step\": \"build\", \"run\": [\"false\"], \"reads\": [\"a\"], \"fix\": \"mend the build\"}"
  let file = described(
    [failing, step("test", "\"needs\": [\"build\"], \"reads\": [\"a\", \"b\"]"), step("other")]
      .joined(
        separator: ","))
  try inRepository(["a": "1", "b": "1", ".gitignore": "ran\n", descriptionFile: file]) { folder in
    let (status, said) = try run(folder)
    #expect(status == 1)
    #expect(
      entries(said) == [
        "p: build failed: false ended with exit status 1: mend the build",
        "p: test not run, as build failed, which it rests on", "p: other passed",
      ])
    #expect(said.last == .failed("gate: failed at p/build p/test"))
    #expect(ran(in: folder) == ["other"])
  }
}

/// What the skipped step left may be gone: a build folder cleaned, another branch's build in its place.
@Test func aNeedThatWasSkippedRunsFirstForTheStepThatRuns() throws {
  let file = described(
    [step("build"), step("test", "\"needs\": [\"build\"], \"reads\": [\"a\", \"b\"]")].joined(
      separator: ","))
  try inRepository(["a": "1", "b": "1", ".gitignore": "ran\n", descriptionFile: file]) { folder in
    _ = try run(folder)
    #expect(ran(in: folder) == ["build", "test"])
    _ = try run(folder)
    #expect(ran(in: folder) == ["build", "test"])
    try write(["b": "2"], in: folder)
    let said = try entriesSaid(in: folder)
    #expect(
      said.contains("p: build, which was skipped, runs first, as test needs what it leaves"),
      "\(said)")
    #expect(ran(in: folder) == ["build", "test", "build", "test"])
  }
}

/// What it needs is made another way then, though no file it reads itself changed.
@Test func aStepRunsAgainOnceTheEntryOfAStepItNeedsChanges() throws {
  func file(_ word: String) -> String {
    described(
      [
        step("build", "\"environment\": {\"A\": \"\(word)\"}, \"reads\": [\"a\"]"),
        step("test", "\"needs\": [\"build\"], \"reads\": [\"a\", \"b\"]"),
        step("other", "\"reads\": [\"b\"]"),
      ].joined(separator: ","))
  }
  try inRepository(["a": "1", "b": "1", ".gitignore": "ran\n", descriptionFile: file("x")]) {
    folder in
    _ = try run(folder)
    try write([descriptionFile: file("y")], in: folder)
    _ = try run(folder)
    #expect(ran(in: folder) == ["build", "test", "other", "build", "test"])
  }
}

/// Both that need it fail, and what itself needs the broken one never runs on what that one left.
@Test(arguments: [
  // by the same step, and by the one that failed itself before
  (needs: "b", said: "p: d not run, as b failed, which it rests on"),
  (
    needs: "a",
    said:
      "p: d failed: a, which it needs, failed, so it did not run\nb, which it needs, failed, so it did not run"
  ),
])
func aNeedWhoseOwnNeedFailsAsItRunsFirstIsRunForNoLaterStep(needs: String, said: String) throws {
  let file = described(
    [
      "{\"step\": \"a\", \"run\": [\"sh\", \"-c\", \"echo a >> ran; false\"], \"only-in-all\": true, \"reads\": [\"a\"], "
        + "\"fix\": \"mend a\"}",
      step("b", "\"needs\": [\"a\"], \"only-in-all\": true, \"reads\": [\"a\"]"),
      step("c", "\"needs\": [\"\(needs)\"], \"reads\": [\"a\"]"),
      step("d", "\"needs\": [\"b\"], \"reads\": [\"a\"]"),
    ].joined(separator: ","))
  try inRepository(["a": "1", ".gitignore": "ran\n", descriptionFile: file]) { folder in
    let (status, lines) = try run(folder)
    #expect(status == 1)
    #expect(lines.last == .failed("gate: failed at p/c p/d"))
    #expect(entries(lines).last == said, "\(lines)")
    #expect(ran(in: folder) == ["a"], "\(lines)")
  }
}

/// Its program is stored and then tested: where the first fails the second is named as not run, and not as no step.
@Test func aSuiteThatWasNotRunIsStillAStepOfThePart() throws {
  let file = described(
    [
      "{\"step\": \"release\", \"run\": [\"false\"], \"ships\": {\"files\": [\"out/a\"], \"tested-by\": [\"smoke\"]}, "
        + "\"reads\": [\"a\"], \"fix\": \"mend it\"}",
      step("smoke", "\"needs\": [\"release\"], \"reads\": [\"a\"]"),
    ].joined(separator: ","))
  try inRepository(["a": "1", ".gitignore": "ran\nout/\n", descriptionFile: file]) { folder in
    let (_, said) = try run(folder)
    #expect(said.last == .failed("gate: failed at p/release p/smoke"), "\(said)")
    #expect(!entries(said).contains { $0.contains("is no test step of") }, "\(said)")
  }
}

/// The words are given to the program under which they run, in the entry's folder and with its variables.
@Test func aProgramRunsUnderAnotherInItsFolder() throws {
  let file = described(
    "{\"step\": \"unit\", \"run\": [\"sh\", \"-c\", \"echo it: $A $B $(cat inside)\"], \"under\": [\"env\", \"B=2\"], "
      + "\"in\": \"folder\", \"environment\": {\"A\": \"1\"}, \"says\": \"it: \", \"always-runs\": true, \"fix\": \"mend it\"}"
  )
  try inRepository(["folder/inside": "3", descriptionFile: file]) { folder in
    let said = try entriesSaid(in: folder)
    #expect(
      said.first == "p: unit: it: 1 2 3")
  }
}

@Test func aFileTheProgramDeletesIsNoneLeftUnchanged() throws {
  let file = described(
    "{\"step\": \"generated\", \"run\": [\"rm\", \"a\"], \"leaves-unchanged\": [\"a\"], \"always-runs\": true, "
      + "\"fix\": \"mend it\"}")
  try inRepository(["a": "1", descriptionFile: file]) { folder in
    let said = try entriesSaid(in: folder)
    #expect(
      said.first
        == "p: generated failed: rm a left no a, which \"leaves-unchanged\" says it writes: mend it"
    )
  }
}

/// A run that prints the fix of each failure itself is given no filler for one.
@Test func aRunThatPrintsItsOwnFixIsSaidTo() throws {
  let file = described(
    #"{"step": "red", "run": ["sh", "-c", "echo a:1: write b; false"], "always-runs": true, "prints-its-fix": true}"#
  )
  try inRepository(["a": "1", descriptionFile: file]) { folder in
    let said = try entriesSaid(in: folder)
    #expect(
      said.first?.hasSuffix(
        "a:1: write b\nsh -c echo a:1: write b; false ended with exit status 1: do what its own lines above say"
      )
        == true, "\(said)")
  }
}

@Test func thePartsWhyIsToldWithAFailureInIt() throws {
  let file = described(
    "{\"step\": \"red\", \"run\": [\"false\"], \"always-runs\": true, \"fix\": \"mend it\"}"
  ).replacing("\"part\": \"p\"", with: "\"part\": \"p\", \"why\": \"it holds the release\"")
  try inRepository(["a": "1", descriptionFile: file]) { folder in
    let said = try entriesSaid(in: folder)
    #expect(
      said.first
        == "p: red failed: false ended with exit status 1: mend it\none-gate.json says why the part p is there: it holds "
        + "the release")
  }
}

@Test func aStepLeftToTheOtherSystemDoesNotFailHereForWhatItNeeds() throws {
  let other: GateSystem = GateSystem.current == .linux ? .macOS : .linux
  let file = described(
    [
      "{\"step\": \"build\", \"run\": [\"false\"], \"always-runs\": true, \"fix\": \"mend it\"}",
      step(
        "screens",
        "\"needs\": [\"build\"], \"only-on\": \"\(other.described)\", \"always-runs\": true"),
    ].joined(separator: ","))
  try inRepository(["a": "1", descriptionFile: file]) { folder in
    let (_, said) = try run(folder)
    #expect(said.last == .failed("gate: failed at p/build"), "\(said)")
  }
}

/// A generator's file that the repository does not have yet, which a rule before the generator could not see.
@Test func aRuleOnLinesSeesAFileThatACheckBeforeItMade() throws {
  func rule(_ name: String) -> String {
    "{\"check\": \"\(name)\", \"refuse-lines\": {\"pattern\": \"planted\", \"among\": [\"src\"]}, \"fix\": \"mend it\"}"
  }
  let generator =
    #"{"check": "generate", "run": ["sh", "-c", "echo planted > src/made"], "fix": "f"}"#
  let file = described(
    "", checks: [rule("first"), generator, rule("second")].joined(separator: ","))
  try inRepository(["src/a": "1\n", descriptionFile: file]) { folder in
    let said = try entriesSaid(in: folder)
    #expect(
      said == [
        "p: first passed", "p: generate passed",
        "p: second failed: src/made:1: planted\neach line above holds what planted takes: mend it",
      ])
  }
}

/// A writer mends the lines of every rule after one run.
@Test func everyRuleOnLinesThatStandTogetherIsToldInOneRun() throws {
  func rule(_ name: String, _ pattern: String) -> String {
    "{\"check\": \"\(name)\", \"refuse-lines\": {\"pattern\": \"\(pattern)\", \"among\": [\"a\"]}, \"fix\": \"mend \(name)\"}"
  }
  let file = described(
    step("unit"),
    checks: [
      rule("first", "one"), rule("second", "two"), rule("third", "three"),
      "{\"check\": \"build\", \"run\": [\"true\"], \"fix\": \"mend it\"}", rule("fourth", "four"),
    ].joined(separator: ","))
  try inRepository(["a": "one three four\n", descriptionFile: file]) { folder in
    let (_, said) = try run(folder)
    #expect(
      entries(said) == [
        "p: first failed: a:1: one three four\neach line above holds what one takes: mend first",
        "p: second passed",
        "p: third failed: a:1: one three four\neach line above holds what three takes: mend third",
      ], "they stand in the order of the file, and the program after them does not run")
    #expect(said.last == .failed("gate: stopped at p/first p/third"), "\(said)")
  }
}

@Test func aPlantedFaultPassesOnlyByTheWordsItIsRefusedWith() throws {
  func said(_ script: String) throws -> [String] {
    let file = described(
      "{\"step\": \"planted\", \"run\": [\"sh\", \"-c\", \"\(script)\"], \"must-fail\": true, \"prints\": [\"no member\"], "
        + "\"always-runs\": true, \"fix\": \"mend the plant\"}")
    return try inRepository(["a": "1", descriptionFile: file]) { entries(try run($0).said) }
  }
  let refused = try said("echo no member; exit 1")
  #expect(refused.first == "p: planted passed")
  let passed = try said("echo no member")
  #expect(
    passed.first
      == "p: planted failed: no member\nsh -c echo no member passed, where it has to fail: mend the plant"
  )
  let otherWords = try said("echo another; exit 1")
  #expect(
    otherWords.first
      == "p: planted failed: another\nsh -c echo another; exit 1 printed no \"no member\": mend the plant"
  )
}

@Test func aFileWrittenAnewIsRefusedOnceAndPassesAsItWasWritten() throws {
  let file = described(
    "{\"step\": \"generated\", \"run\": [\"sh\", \"-c\", \"echo new > a\"], \"leaves-unchanged\": [\"a\"], "
      + "\"always-runs\": true, \"fix\": \"mend the program\"}")
  try inRepository(["a": "old\n", descriptionFile: file]) { folder in
    let first = try entriesSaid(in: folder)
    let keep =
      isInTheContainer
      ? "the copy this run is of is deleted: run it in the checkout, and keep what it writes with the change"
      : "git diff -- a shows what changed: keep it with the change"
    #expect(
      first.first
        == "p: generated failed: sh -c echo new > a wrote a anew, which the checkout did not hold as it writes it; "
        + "\(keep); mend the program")
    let second = try entriesSaid(in: folder)
    #expect(second.first == "p: generated passed")
  }
}

@Test func theLinesAStepSaysAreShownAndItsWhyIsToldWhenItFails() throws {
  let news = described(
    "{\"step\": \"news\", \"run\": [\"printf\", \"news: 2 of 3\\nmore\\n\"], \"says\": \"news: \", \"always-runs\": true, "
      + "\"fix\": \"mend it\"},"
      + "{\"step\": \"red\", \"run\": [\"false\"], \"always-runs\": true, \"why\": \"it holds the release\", \"fix\": \"mend it\"}"
  )
  try inRepository(["a": "1", descriptionFile: news]) { folder in
    let said = try entriesSaid(in: folder)
    #expect(
      said == [
        "p: news: news: 2 of 3", "p: news passed",
        "p: red failed: false ended with exit status 1: mend it\none-gate.json says why red is there: it holds the release",
      ])
  }
}

@Test func theFolderOfThePartIsSharedByItsEntriesAndGoneAfter() throws {
  let file = described(
    "{\"step\": \"use\", \"run\": [\"sh\", \"-c\", \"cat $0/made; echo $0 > where\", \"{folder}\"], \"says\": \"left\", "
      + "\"always-runs\": true, \"fix\": \"mend it\"}",
    checks:
      "{\"check\": \"make\", \"run\": [\"sh\", \"-c\", \"echo left > $A/made\"], \"environment\": {\"A\": \"{folder}\"}, "
      + "\"fix\": \"mend it\"}")
  try inRepository(["a": "1", ".gitignore": "where\n", descriptionFile: file]) { folder in
    let said = try entriesSaid(in: folder)
    #expect(said.contains("p: use: left"))
    let made = try String(contentsOfFile: "\(folder)/where", encoding: .utf8).trimmingCharacters(
      in: .newlines)
    #expect(!FileManager.default.fileExists(atPath: made))
  }
}

/// The clock stands still until the line is printed, however long the shell takes to come there, and goes on a minute later.
@Test func aProgramThatFallsSilentIsEnded() throws {
  let file = described(
    "{\"step\": \"hangs\", \"run\": [\"sh\", \"-c\", \"echo began; touch printed; sleep 900\"], "
      + "\"stops-when-silent\": 1, \"always-runs\": true, \"fix\": \"mend it\"}")
  try inRepository(["a": "1", ".gitignore": "printed\n", descriptionFile: file]) { folder in
    let said = try entriesSaid(
      in: folder, clock: clockThatStands(untilThereIs: "\(folder)/printed"))
    #expect(
      said == [
        "p: hangs failed: began\nsh -c echo began; touch printed; sleep 900 printed nothing for 1 s after these lines, so it "
          + "was ended as hung (where what its last line began takes longer, raise \"stops-when-silent\"): mend it"
      ])
  }
}

/// It prints four lines, each once the one before was looked for, and each 1.5 s after it by the clock: none falls silent
/// for the 2 s it may, and all of them take longer.
@Test func aProgramThatPrintsRunsOnPastTheSilenceItMayFallIn() throws {
  let file = described(
    "{\"step\": \"talks\", \"run\": [\"sh\", \"-c\", \"for i in 1 2 3 4; do echo $i; touch printed-$i; "
      + "until [ -e looked-$i ]; do sleep 0.05; done; done\"], "
      + "\"stops-when-silent\": 2, \"always-runs\": true, \"fix\": \"mend it\"}")
  try inRepository(["a": "1", ".gitignore": "*-[0-4]\n", descriptionFile: file]) { folder in
    let start = ContinuousClock.now
    let said = try entriesSaid(in: folder) {
      let printed = (1...4).filter {
        FileManager.default.fileExists(atPath: "\(folder)/printed-\($0)")
      }.count
      _ = FileManager.default.createFile(atPath: "\(folder)/looked-\(printed)", contents: nil)
      return start + .seconds(1.5) * printed
    }
    // its own line, and the part's at the end
    #expect(said == ["p: talks passed", "p: passed talks"])
  }
}

/// With a bound on its silence or none: one that never falls silent would run on for an hour by the first alone.
@Test(arguments: ["", "\"stops-when-silent\": 30, "])
func aProgramThatPrintsOnIsEndedAtItsBound(silence: String) throws {
  let file = described(
    "{\"step\": \"talks\", \"run\": [\"sh\", \"-c\", \"while :; do echo on; sleep 0.2; done\"], \(silence)"
      + "\"stops-after\": 1, \"always-runs\": true, \"fix\": \"mend it\"}")
  try inRepository(["a": "1", descriptionFile: file]) { folder in
    let said = try entriesSaid(in: folder)
    #expect(said.first?.contains("ended with its stop past its bound of 1 s: ") == true, "\(said)")
    #expect(
      said.first?.hasSuffix(", or give it longer (\"stops-after\"): mend it") == true, "\(said)")
    // its writer gives no argument of the library's
    #expect(said.first?.contains("stoppingAfter") == false, "\(said)")
  }
}

@Test func anEntryForTheOtherSystemIsLeftToItInTheLastLine() throws {
  let other: GateSystem = GateSystem.current == .linux ? .macOS : .linux
  let file = described(
    step("screens", "\"only-on\": \"\(other.described)\", \"reads\": [\"a\"]"),
    checks:
      "{\"check\": \"signing\", \"run\": [\"false\"], \"only-on\": \"\(other.described)\", \"fix\": \"mend it\"}"
  )
  try inRepository(["a": "1", descriptionFile: file]) { folder in
    let (status, said) = try run(folder)
    #expect(status == 0)
    #expect(
      said.last.map { "\($0)".contains("; left to \(other.rawValue): p/signing p/screens; ") }
        == true, "\(said)")
  }
}

/// The SHA-256 of each file is taken by a program that is given the files by their paths, more of them than one program's
/// words hold.
@Test func aFileOfAFolderThatIsToBeLeftUnchangedIsFoundAmongMoreThanOneProgramIsGiven() throws {
  // folders in one another, so that fewer files are as many words' bytes: a name has 255 bytes at the most, and a whole path
  // 1,023 on macOS, of which the repository's folder there takes 50 or more, so a path has 612 here; one program is given
  // 1 MiB of words on Linux, 9 bytes more counted for each path, and these files' are more
  let deep = [String](repeating: String(repeating: "n", count: 200), count: 3).joined(
    separator: "/")
  let names = (1000..<2800).map { "made/\(deep)/\($0)" }
  // the paths that the program is given are longer, as they are whole
  let given = portions(of: names, after: [])
  try #require(given.count > 1, "one program takes all \(names.count) files")
  let last = try #require(names.last)
  let file = described(
    "{\"step\": \"generated\", \"run\": [\"sh\", \"-c\", \"echo new > \(last)\"], "
      + "\"leaves-unchanged\": [\"made\"], \"always-runs\": true, \"fix\": \"mend it\"}")
  var files = Dictionary(uniqueKeysWithValues: names.map { ($0, "1") })
  files[descriptionFile] = file
  try inRepository(files) { folder in
    let said = try entriesSaid(in: folder)
    let first = try #require(said.first)
    #expect(first.hasPrefix("p: generated failed: sh -c "), "\(said)")
    #expect(first.contains(" wrote made anew, which "), "\(said)")
  }
}

/// By itself and in its folder: the program that hashes the files says of it what whoever wrote the step cannot use.
@Test(
  .enabled(if: geteuid() != 0, "root reads a file whatever its rights are"),
  arguments: ["made/locked", "made"])
func aFileToBeLeftUnchangedThatIsNotReadIsToldWithTheSystemsWordsAndTheMend(named: String) throws {
  let file = described(
    "{\"step\": \"generated\", \"run\": [\"true\"], \"leaves-unchanged\": [\"\(named)\"], "
      + "\"always-runs\": true, \"fix\": \"mend it\"}")
  try inRepository(["made/locked": "1", "made/a": "1", descriptionFile: file]) { folder in
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o000], ofItemAtPath: "\(folder)/made/locked")
    let said = try entriesSaid(in: folder)
    let first = try #require(said.first)
    #expect(
      first.contains(
        "/made/locked was not read, as the system answered Permission denied: nothing is known of what it holds, so mend "
          + "what keeps this process from it, its rights or the volume it is on, and run the command again"
      ),
      "\(said)")
    #expect(!first.contains("sha256sum"), "\(said)")
    #expect(!first.contains("shasum"), "\(said)")
  }
}

@Test(arguments: ["echo new > made/a", "echo new > made/c", "rm made/b"])
func aFileOfAFolderToBeLeftUnchangedIsNotToBeChangedAddedOrRemoved(script: String) throws {
  let file = described(
    "{\"step\": \"generated\", \"run\": [\"sh\", \"-c\", \"\(script)\"], "
      + "\"leaves-unchanged\": [\"made\"], \"always-runs\": true, \"fix\": \"mend it\"}")
  try inRepository(["made/a": "1", "made/b": "1", descriptionFile: file]) { folder in
    let said = try entriesSaid(in: folder)
    let first = try #require(said.first)
    #expect(first.hasPrefix("p: generated failed: sh -c "), "\(said)")
    #expect(first.contains(" wrote made anew, which "), "\(said)")
  }
}
