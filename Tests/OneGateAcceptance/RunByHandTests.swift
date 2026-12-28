import Foundation
import OneGate
import OneGateFixtures
import Testing

private let system = GateSystem.current == .linux ? "linux" : "macOS"
private let other = GateSystem.current == .linux ? "macOS" : "linux"

@Test func aRunByHandIsRefusedWhereTheSystemsLeaveThisOneOut() throws {
  try inRepository([
    "src/a": "1", ".gitignore": "ran\n",
    "one-gate.json": describedGate(describedStep("unit", "echo unit >> ran"), systems: [other]),
  ]) { folder in
    for words in [["src"], ["--step", "src/unit"]] {
      let refused = try attemptInOneLog(
        [try besideTheTests("one-gate"), "test"] + words, in: folder)
      #expect(refused.end == .exited(1), "\(refused.log)")
      #expect(
        refused.log.hasSuffix(
          "one-gate.json has no \(system) among its \"systems\", so nothing of it runs here"),
        "\(refused.log)")
    }
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/ran"))
  }
}

/// Else it would pass with nothing run.
@Test func aPartOrAStepForTheOtherSystemIsRefusedByItsName() throws {
  let away = describedStep("away", "echo away >> ran").replacing(
    "\"step\": \"away\",", with: "\"step\": \"away\", \"only-on\": \"\(other)\",")
  let gate = describedGate(away).replacing(
    "\n  ]\n}",
    with: ",\n    {\"part\": \"docs\", \"only-on\": \"\(other)\", \"steps\": "
      + "[\(describedStep("links", "echo links >> ran"))]}\n  ]\n}")
  try inRepository(["src/a": "1", ".gitignore": "ran\n", "one-gate.json": gate]) { folder in
    for (words, refused) in [
      (["docs"], "the part docs"), (["src", "docs"], "the part docs"),
      (["--step", "src/away"], "the step src/away"),
      (["--step", "docs/links"], "the step docs/links"),
    ] {
      let said = try attemptInOneLog([try besideTheTests("one-gate"), "test"] + words, in: folder)
      #expect(said.end == .exited(1), "\(words) \(said.log)")
      #expect(
        said.log.hasSuffix("\(refused) runs on \(other) alone, and this is \(system)"),
        "\(said.log)")
    }
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/ran"))
  }
}

/// The program a step or a check runs is trusted for the tests of it that other entries run, which a run of the one by
/// itself leaves out.
@Test func aRunByHandNamesTheEntriesThatTestItsProgramAsNotRun() throws {
  func testedBy(_ entry: String, _ name: String, _ testers: String) -> String {
    entry.replacing(
      "\"fix\": \"mend \(name)\"", with: "\"tested-by\": [\(testers)], \"fix\": \"mend \(name)\"")
  }
  let gate = describedGate(
    describedStep("tests", "true"), describedStep("more", "true"),
    testedBy(describedStep("judge", "true"), "judge", "\"build\", \"tests\", \"more\""),
    checks: [
      describedCheck("build", "true"),
      testedBy(describedCheck("rule", "true"), "rule", "\"build\""),
    ])
  try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
    for (words, said) in [
      (["--step", "src/judge"], "step runs: tests, more"),
      (["--check", "src/rule"], "check runs: build"),
    ] {
      let passed = try oneGate("test", words[0], words[1], in: folder)
      #expect(passed.end == .exited(0), "\(passed.log)")
      #expect(
        passed.log.contains("gate: not run, though it tests the program this \(said)\n"),
        "\(passed.log)")
    }
  }
}

/// A run of all alone keeps what a step ships, once the suites that are named have passed after it: a run by hand
/// runs none of them, of the step asked for or of one it needs.
@Test func aRunByHandOfAStepThatShipsAsksForNoneOfItsSuites() throws {
  func ships(_ entry: String, _ name: String, _ more: String = "") -> String {
    entry.replacing(
      "\"fix\": \"mend \(name)\"",
      with: "\(more)\"ships\": {\"files\": [\"out/\(name)\"], \"tested-by\": [\"smoke\"]}, "
        + "\"fix\": \"mend \(name)\"")
  }
  let gate = describedGate(
    ships(describedStep("pack", "mkdir -p out && echo >out/pack"), "pack"),
    ships(
      describedStep("release", "echo >out/release"), "release", "\"needs\": [\"pack\"], "),
    describedStep("smoke", "false"))
  try inRepository(["src/a": "1", ".gitignore": "out/\n", "one-gate.json": gate]) { folder in
    for step in ["pack", "release"] {
      let passed = try oneGate("test", "--step", "src/\(step)", in: folder)
      #expect(passed.end == .exited(0), "\(passed.log)")
      #expect(passed.log.contains("src: passed"), "\(passed.log)")
    }
    #expect(FileManager.default.fileExists(atPath: "\(folder)/out/release"))
  }
}

/// The parts it was asked for were read before it waited for its turn, so it would run what the file says no more.
@Test func aRunByHandIsRefusedWhereTheFileChangedWhileItWaitedForItsLock() throws {
  let name = "test-\(UUID().uuidString)"
  let file = describedGate(describedStep("unit", "echo ran >> ran")).replacing(
    "  \"parts\"", with: "  \"lock\": \"\(name)\",\n  \"parts\"")
  try inRepository(["src/a": "1", ".gitignore": "ran\nsaid\n", "one-gate.json": file]) { folder in
    defer { removeTheLock(ofTheGate: name) }
    let holding = try takeTheLock(lockPath(ofTheGate: name))
    let output = "\(folder)/said"
    let waiting = try Running(
      [try besideTheTests("one-gate"), "test", "src"], in: folder, output: .file(output),
      errors: .file(output))
    func said() -> String { (try? String(contentsOfFile: output, encoding: .utf8)) ?? "" }
    let limit = ContinuousClock.now + .seconds(secondsUntilATestGivesUp)
    while !said().contains("waiting for the lock of the gate \(name)"),
      ContinuousClock.now < limit
    { usleep(10_000) }
    try write(["one-gate.json": file.replacing("echo ran", with: "echo again")], in: folder)
    close(holding)
    #expect(try waiting.wait() == .exited(1), "\(said())")
    #expect(
      said().contains(
        "one-gate.json was changed while this run waited for its turn: run it again, one-gate test src"
      ), "\(said())")
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/ran"))
  }
}

/// This machine's pass says nothing of the other system's entries, so it names them.
@Test func aPassOfThisMachineNamesWhatItLeftToTheOtherSystem() throws {
  func away(_ entry: String, _ key: String, _ name: String) -> String {
    entry.replacing(
      "\"\(key)\": \"\(name)\",",
      with: "\"\(key)\": \"\(name)\",\n          \"only-on\": \"\(other)\",")
  }
  let gate = describedGate(
    describedStep("unit", "true"), away(describedStep("away", "false"), "step", "away")
  ).replacing(
    "\n  ]\n}",
    with: """
      ,
          {
            "part": "docs",
            "only-on": "\(other)",
            "steps": [
      \(describedStep("links", "false"))
            ]
          }
        ]
      }
      """)
  try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
    let all = try oneGate(
      "test", "--all", in: folder, environment: ["ONE_GATE_CONTAINER": "a test"])
    #expect(all.end == .exited(0), "\(all.log)")
    let passed = try oneGate("passed", "--here", in: folder)
    #expect(passed.end == .exited(0), "\(passed.log)")
    #expect(
      passed.log.hasSuffix("), but for what it left to the other system: src/away docs"),
      "\(passed.log)")
  }
}
