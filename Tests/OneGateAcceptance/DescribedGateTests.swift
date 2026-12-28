import Foundation
import OneGate
import OneGateFixtures
import Testing

@Test func oneGateRunsTheStepsOneGateJSONDescribesFromTheCheckoutsRoot() throws {
  try inRepository([
    "src/a": "1", "other": "1",
    "one-gate.json": describedGate(
      describedStep("unit", "grep -q 1 src/a"), describedStep("more", "true", reads: "other")),
  ]) { folder in
    let version = try oneGate("version", in: folder).log
    // from a folder below the root, and from a git hook, whose GIT_DIR names the repository another way
    let first = try oneGate("test", in: "\(folder)/src", environment: ["GIT_DIR": "\(folder)/.git"])
    #expect(first.end == .exited(0), "\(first.log)")
    #expect(
      first.log.contains("gate: one-gate \(version) runs what "),
      "\(first.log)")
    #expect(
      first.log.contains("gate: the files meet the standard"), "\(first.log)")
    #expect(first.log.contains("src: passed unit more"), "\(first.log)")

    try write(["src/a": "1 2"], in: folder)
    let changed = try oneGate("test", in: folder)
    #expect(
      changed.log.contains("src: passed unit; skipped more"), "\(changed.log)")

    // as in the container, whose run this is
    let all = try oneGate(
      "test", "--all", in: folder, environment: ["ONE_GATE_CONTAINER": "a test"])
    #expect(all.end == .exited(0), "\(all.log)")
    let again = try oneGate("test", in: folder)
    #expect(
      again.log.contains(
        try Regex(", OneGate \(version) \\([0-9a-f]{12}\\) for the tree ")),
      "\(again.log)")
    #expect(again.log.contains(", so nothing ran"), "\(again.log)")

    // a whole pass is of the program that gave it, so that of another build is not taken, and every check runs; a step's
    // own is of the counts of what runs it, which are the same
    let kept = try gitAnswer(["rev-parse", "--path-format=absolute", "--git-dir"], in: folder)
    try passing(
      [
        "sh", "-c",
        "grep -rl 'OneGate \(version) (' \(kept) | xargs sed -i.old 's/OneGate \(version) ([0-9a-f]*)/OneGate \(version) (000000000000)/g'",
      ],
      fix: "look at where the records are kept")
    let rebuilt = try oneGate("test", in: folder)
    #expect(rebuilt.log.contains("src: skipped unit more"), "\(rebuilt.log)")
    #expect(!rebuilt.log.contains(", so nothing ran"), "\(rebuilt.log)")

    try write(["src/a": "2"], in: folder)
    let failed = try oneGate("test", in: folder)
    #expect(failed.end == .exited(1))
    #expect(
      failed.log.contains("sh -c grep -q 1 src/a ended with exit status 1: mend unit"),
      "\(failed.log)")

    let unknown = try oneGate("tests", in: folder)
    #expect(unknown.end == .exited(1))
    #expect(
      unknown.log.hasPrefix(
        "one-gate: OneGate \(version) has no subcommand tests: one-gate test [--all [--give-way] [--note]], "
      ),
      "\(unknown.log)")
    #expect(unknown.log.contains(", one-gate format, "), "\(unknown.log)")
    #expect(unknown.log.hasSuffix(", one-gate version"), "\(unknown.log)")
  }
}

/// Asked in a folder of no repository, on a PATH with no Swift, as a program that is set up is.
@Test(arguments: subcommands.map(\.name))
func eachSubcommandAnswersHelpWithItsUsage(_ name: String) throws {
  try inFolder { folder in
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    let help = try oneGate(
      name, "--help", in: folder, environment: ["PATH": "/usr/bin:/bin", "HOME": folder])
    #expect(help.end == .exited(0), "\(help.log)")
    #expect(
      help.log.split(separator: "\n").map(String.init).starts(with: usages(of: name)),
      "\(help.log)")
  }
}

/// What is asked of a program first, in a folder of no repository and with no Swift.
@Test func theProgramSaysItsVersionAndItsSubcommandsHoweverItIsAsked() throws {
  try inFolder { folder in
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    let environment = ["PATH": "/usr/bin:/bin", "HOME": folder]
    let version = try oneGate("version", in: folder, environment: environment)
    let asked = try oneGate("--version", in: folder, environment: environment)
    #expect(asked.end == .exited(0))
    #expect(asked.log == version.log)
    for word in ["help", "--help"] {
      let help = try oneGate(word, in: folder, environment: environment)
      #expect(help.end == .exited(0), "\(help.log)")
      #expect(
        help.log.split(separator: "\n").map(String.init).starts(with: usages()),
        "\(help.log)")
      // of one subcommand, as that one's own --help says it
      let ofOne = try oneGate(word, "test", in: folder, environment: environment)
      #expect(ofOne.end == .exited(0), "\(ofOne.log)")
      let its = try oneGate("test", "--help", in: folder, environment: environment)
      #expect(
        ofOne.log == its.log, "\(ofOne.log)\n\(its.log)")
      for (words, unknown) in [(["tests"], "tests"), (["test", "--all"], "--all")] {
        let other = try attemptInOneLog(
          [try besideTheTests("one-gate"), word] + words, in: folder,
          environment: .ofThisProcess(adding: environment))
        #expect(other.end == .exited(1))
        #expect(
          other.log
            == "one-gate: one-gate \(word) takes no \(unknown): it takes one subcommand, or none for all of them: "
            + usage())
      }
    }
    let word = try oneGate("--version", "test", in: folder, environment: environment)
    #expect(word.end == .exited(1))
    #expect(
      word.log
        == "one-gate: one-gate --version takes no test: one-gate --version alone says the version")
  }
}

/// What the file says beside its parts is held, and a run waits for another that holds its lock.
@Test func theFrozenFilesAndTheLockOfTheDescriptionAreHeld() throws {
  let name = "test-\(UUID().uuidString)"
  let file = describedGate(describedStep("unit", "echo ran")).replacing(
    "  \"parts\"",
    with: "  \"lock\": \"\(name)\",\n  \"frozen\": { \"src/a\": \"00\" },\n  \"parts\"")
  try inRepository(["src/a": "1", "one-gate.json": file]) { folder in
    let refused = try oneGate("standard", in: folder)
    #expect(refused.end == .exited(1))
    #expect(
      refused.log.contains("\"frozen\" of one-gate.json"), "\(refused.log)")

    // the file is changed while the run waits for the lock this process holds
    let held = file.replacing("  \"frozen\": { \"src/a\": \"00\" },\n", with: "")
    try write(["one-gate.json": held], in: folder)
    defer { removeTheLock(ofTheGate: name) }
    let holding = try takeTheLock(lockPath(ofTheGate: name))
    let output = "\(folder)/.git/said"
    let waiting = try Running(
      [try besideTheTests("one-gate"), "test"], in: folder, output: .file(output),
      errors: .file(output))
    func said() -> String { (try? String(contentsOfFile: output, encoding: .utf8)) ?? "" }
    let limit = ContinuousClock.now + .seconds(secondsUntilATestGivesUp)
    while !said().contains("waiting for the lock of the gate \(name)"),
      ContinuousClock.now < limit
    { usleep(10_000) }
    try write(["one-gate.json": held.replacing("echo ran", with: "echo again")], in: folder)
    close(holding)
    #expect(try waiting.wait() == .exited(1), "\(said())")
    #expect(
      said().contains(
        "one-gate.json was changed while this run waited for its turn: run it again, one-gate test"),
      "\(said())")
  }
}

/// An agent told to write a description there would write a second one. Each subcommand that goes by the description says
/// what moves the repository, and what runs a branch that is not to move yet, with its words as a shell takes them.
@Test func aCheckoutThatHasNotMovedIsToldWhatMovesItAndWhatRunsItYet() throws {
  try inRepository(["a": "1", "onegate.json": "{}"]) { folder in
    let root = try gitAnswer(["rev-parse", "--show-toplevel"], in: folder)
    let refusal =
      "\(root) has onegate.json, the description of onegate, the program before one-gate: run one-gate format, which "
      + "moves this repository, then one-gate test. A branch that is not to move yet is run by onegate: onegate"
    for name in subcommands.filter({ $0.place == .checkout }).map(\.name) {
      let refused = try oneGateOnAMachineOfItsOwn(
        name, "iPhone 17 $x", "--", "{udid}", in: folder)
      let text = refused.log
      #expect(refused.end == .exited(1), "\(name): \(text)")
      #expect(text == "one-gate: \(refusal) \(name) 'iPhone 17 $x' -- '{udid}'", "\(text)")
    }
    // what a run that nobody watches looks at before the description
    try setOriginOnGitHub("git@github.com:owner/app.git", in: folder)
    let unattended = try oneGateOnAMachineOfItsOwn(
      "test", "--all", "--note", "--unattended", in: folder)
    // it ends as one that lacks what it needs, so nothing is noted on the commit
    #expect(unattended.end == .exited(couldNotRun), "\(unattended.log)")
    #expect(
      unattended.log.hasPrefix("\(refusal) test --all --note --unattended\n"),
      "\(unattended.log)")

    try write(["one-gate.json": "{}"], in: folder)
    for name in subcommands.filter({ $0.place == .checkout }).map(\.name) {
      let text = try oneGateOnAMachineOfItsOwn(name, "--all", in: folder).log
      #expect(
        text
          == "one-gate: \(root) has one-gate.json, and onegate.json still, the description of onegate, the program before "
          + "one-gate; one-gate does not read that one: put what was added to onegate.json since into one-gate.json, "
          + "delete onegate.json (git rm onegate.json), and run one-gate \(name) --all", "\(text)")
    }
  }
}

/// What goes by no description is run there as in any repository.
@Test func whatNeedsNoDescriptionRunsInACheckoutThatHasNotMoved() throws {
  try inRepository(["a": "1", "onegate.json": "{}"]) { folder in
    try write(["a": "2", "text": "of nothing\n"], in: folder)
    try git(["add", "a"], in: folder)
    try git(
      ["commit", "--quiet", "-m", "Two\n\nGate: make a (exit 0)\nUntested: none"], in: folder)
    for words in [
      ["trailers", "HEAD"], ["private-names", "--commit", "HEAD"], ["version"], ["running"],
      ["help"],
    ] {
      let ran = try attemptInOneLog([try besideTheTests("one-gate")] + words, in: folder)
      #expect(ran.end == .exited(0), "\(words): \(ran.log)")
      #expect(!ran.log.contains(" has onegate.json"), "\(words): \(ran.log)")
    }
    let review = try oneGate(
      "review", "findings", in: folder, environment: ["HOME": "\(folder)/none"])
    #expect(!review.log.contains(" has onegate.json"), "\(review.log)")
  }
}

@Test func aCheckoutWithoutADescriptionIsToldOneToWrite() throws {
  try inRepository(["server/a": "1"]) { folder in
    let root = try gitAnswer(["rev-parse", "--show-toplevel"], in: folder)
    let none = try oneGateOnAMachineOfItsOwn("test", in: folder).log
    let told =
      "one-gate: \(root) holds no one-gate.json, which says what its gate runs: write it at the root, as\n"
    try #require(none.hasPrefix(told), "\(none)")
    try write(["one-gate.json": String(none.dropFirst(told.count)) + "\n"], in: folder)
    // what it was told to write is taken
    let systems = try oneGate("systems", in: folder).log
    #expect(systems == "Linux", "\(systems)")
  }
}

/// The program's own words around the looks, which a call of `gateRun` does not pass through: the description it cannot
/// take, and a commit's trailers, read of what origin lacks alone.
@Test func theProgramRefusesBeforeATestWhatItsTestRefuses() throws {
  let gate = describedGate(describedStep("unit", "true"))
  try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
    func refusals() throws -> [String] {
      try ["test", "look-before-test"].map { name in
        let ran = try oneGateOnAMachineOfItsOwn(name, in: folder)
        #expect(ran.end == .exited(1), "\(ran.log)")
        let text = ran.log
        // from the refusal on: what stands before it names the subcommand
        let refusal = text.firstRange(of: "gate: commit ") ?? text.firstRange(of: "one-gate: ")
        return String(text[(try #require(refusal, "\(text)")).lowerBound...])
      }
    }
    // the first commit has no trailers, and origin holds it
    try git(["clone", "--quiet", "--bare", ".", "\(folder)/../origin"], in: folder)
    try git(["remote", "add", "origin", "\(folder)/../origin"], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    let held = try oneGate("look-before-test", in: folder)
    #expect(held.end == .exited(0), "\(held.log)")
    #expect(held.log.contains("no commit waits for a push"), "\(held.log)")

    try write(["src/a": "2"], in: folder)
    try commit("Two", in: folder)
    let ofTrailers = try refusals()
    #expect(ofTrailers[0] == ofTrailers[1])
    #expect(
      ofTrailers[0].contains(" Two: git reads no Gate: and Untested: trailer"), "\(ofTrailers)")

    try write(["one-gate.json": gate.replacing("\"fix\"", with: "\"fxi\"")], in: folder)
    let ofTheDescription = try refusals()
    #expect(ofTheDescription[0] == ofTheDescription[1])
    #expect(ofTheDescription[0].contains("fxi"), "\(ofTheDescription)")
  }
}

/// Its writer would be told to write a file that is there.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a file whatever its rights, so none is refused: run this test as another user")
)
func aDescriptionThatCannotBeReadIsNotSaidToBeMissing() throws {
  let gate = describedGate(describedStep("unit", "true"))
  try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
    try FileManager.default.setAttributes(
      [.posixPermissions: 0], ofItemAtPath: "\(folder)/one-gate.json")
    let root = try gitAnswer(["rev-parse", "--show-toplevel"], in: folder)
    let ran = try oneGate("test", in: folder)
    #expect(ran.end == .exited(1), "\(ran.log)")
    #expect(
      ran.log.contains(
        "\(root)/one-gate.json was not read, as the system answered Permission denied"),
      "\(ran.log)")
    #expect(!ran.log.contains("holds no one-gate.json"), "\(ran.log)")
  }
}

@Test func aMistakeInTheDescriptionIsRefusedBeforeAnythingRunsAndItsLayoutIsFormats() throws {
  let wrong = describedGate(describedStep("unit", "touch ran")).replacing(
    "\"reads\"", with: "\"read\"")
  try inRepository(["src/a": "1", ".gitignore": "ran\n", "one-gate.json": wrong]) { folder in
    let refused = try oneGate("test", in: folder)
    #expect(refused.end == .exited(1))
    #expect(
      refused.log.contains("one-gate.json:10: the step src/unit has the key \"read\", "),
      "\(refused.log)")

    let right = wrong.replacing("\"read\"", with: "\"reads\"")
    try write(["one-gate.json": right.replacing("  \"parts\"", with: "\"parts\"")], in: folder)
    // what refuses is on the errors, and how long a slow check took on the output
    let errors = "\(folder)/../errors"
    let another = try Running(
      ["env"] + onThisMachine() + [try besideTheTests("one-gate"), "standard"], in: folder,
      output: .file("/dev/null"), errors: .file(errors)
    ).wait()
    #expect(another == .exited(1))
    #expect(
      try String(contentsOfFile: errors, encoding: .utf8)
        == "gate: one-gate.json:3: the file is not laid out as the standard has it, from this line on: run one-gate format\n"
    )
    let format = try oneGate("format", in: folder).log
    #expect(
      format
        == "gate: changed during this run, by the layout or by another's save: one-gate.json\n\(lastOfAFormat)",
      "\(format)")
    #expect(try String(contentsOfFile: "\(folder)/one-gate.json", encoding: .utf8) == right)
    let standard = try oneGate("standard", in: folder)
    #expect(standard.end == .exited(0), "\(standard.log)")
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/ran"))
  }
}

private func lines(_ name: String, among path: String) -> String {
  """
          {
            "check": "\(name)",
            "refuse-lines": { "pattern": "planted", "among": ["\(path)"] },
            "reads": ["\(path)"],
            "fix": "mend \(name)"
          }
  """
}

#if os(Linux)
  /// A check with no reads is held to none, as its part always runs. Those that only read run one after another there, as
  /// a file is of the check that ran when it was opened.
  @Test(.startsAStrace) func oneGateReadsNamesTheLineOfTheCheckOrTheStepWhoseReadsMissAFile()
    throws
  {
    try inRepository([
      "src/a": "1", "other": "1",
      "one-gate.json": describedGate(
        describedStep("whole", "cat src/a"), describedStep("misses", "cat src/a other"),
        systems: ["linux"],
        checks: [
          describedCheck("free", "cat other"), describedCheck("held", "cat src/a", reads: "src"),
          describedCheck("short", "cat src/a other", reads: "src"), lines("lines", among: "src"),
          lines("others-lines", among: "other"),
        ]),
    ]) { folder in
      let (end, text) = try oneGate("reads", in: folder)
      #expect(end == .exited(1), "\(text)")
      for name in ["short", "misses"] {
        #expect(
          text.contains(
            "src/\(name) reads files its reads do not name:\n  other, which it opened\n"),
          "\(text)")
      }
      #expect(
        text.hasSuffix(
          "to its reads; they stand at one-gate.json:18 (src/short), one-gate.json:44 (src/misses)"),
        "\(text)"
      )
      for name in ["free", "held", "lines", "others-lines", "whole"] {
        #expect(!text.contains("src/\(name) reads"), "\(text)")
      }
    }
  }
#endif

/// Work under way runs a part or a step by its name, whatever passed, and leaves no pass behind it.
@Test func aPartOrAStepIsRunByHandAndNoPassIsRecorded() throws {
  try inRepository([
    "src/a": "1", ".gitignore": "ran\n",
    "one-gate.json": describedGate(
      describedStep("unit", "echo unit >> ran"), describedStep("more", "echo more >> ran")),
  ]) { folder in
    func ran() -> String { (try? String(contentsOfFile: "\(folder)/ran", encoding: .utf8)) ?? "" }
    let whole = try oneGate("test", in: folder)
    #expect(whole.end == .exited(0), "\(whole.log)")
    #expect(ran() == "unit\nmore\n")
    let one = try oneGateOnAMachineOfItsOwn("test", "--step", "src/more", in: folder)
    #expect(one.end == .exited(0), "\(one.log)")
    #expect(one.log.contains("src/more alone, on this machine and in no container"))
    #expect(one.log.contains("src/more passed, by hand, in "), "\(one.log)")
    let lines = one.log.split(separator: "\n")
    // after the line of the program and its version
    #expect(
      lines.dropFirst().first?.hasSuffix(
        "no pass is recorded, and the standard is not looked at: one-gate standard looks at it")
        == true, "\(one.log)")
    #expect(
      lines.last?.hasSuffix(
        "s: no pass is recorded, and the standard was not looked at: one-gate standard looks at it")
        == true, "\(one.log)")
    #expect(ran() == "unit\nmore\nmore\n")
    let part = try oneGate("test", "src", in: folder)
    #expect(part.end == .exited(0), "\(part.log)")
    #expect(ran() == "unit\nmore\nmore\nunit\nmore\n")

    // a step that passed by hand alone runs again in the gate's own run
    try write(["src/a": "2"], in: folder)
    let changed = try oneGate("test", "src", in: folder)
    #expect(changed.end == .exited(0), "\(changed.log)")
    let gates = try oneGate("test", in: folder).log
    #expect(gates.contains("src: passed unit more"), "\(gates)")

    for (words, why) in [
      (["test", "server"], "one-gate.json has no part server: name one of src"),
      (
        ["test", "--step", "src/unti"],
        "one-gate.json has no step src/unti: the part src has no check, and the steps src/unit, src/more"
      ),
      (["test", "--step", "src/unit", "--filter", "a"], "src/unit is none: leave it out"),
      (["test", "--filter", "a"], "--step <part>/<step> and after it --filter <text>"),
      (["test", "src", "--all"], "and was given src --all"),
    ] {
      let refused = try attemptInOneLog(
        [try besideTheTests("one-gate")] + words, in: folder)
      #expect(refused.end == .exited(1))
      #expect(refused.log.contains(why), "\(refused.log)")
    }
  }
}

/// The check that is written is asked alone, its fault planted: the one before it, which may take minutes, does not run,
/// and is named at the start and at the end, as it may build what this one takes.
@Test func aCheckIsRunByHandAloneAndSaysTheChecksBeforeItThatWereNotRun() throws {
  let other = GateSystem.current == .linux ? "macOS" : "linux"
  let gate = describedGate(
    describedStep("unit", "echo unit >> ran"),
    checks: [
      describedCheck("build", "echo build >> ran; false"),
      describedCheck("away", "false").replacing(
        "\"check\": \"away\",", with: "\"check\": \"away\", \"only-on\": \"\(other)\","),
      lines("rule", among: "src"), describedCheck("later", "echo later >> ran; false"),
    ]
  ).replacing(
    "\n  ]\n}",
    with: ",\n    {\"part\": \"docs\", \"steps\": [\(describedStep("links", "false"))]}\n  ]\n}")
  try inRepository(["src/a": "1\nplanted\n", ".gitignore": "ran\n", "one-gate.json": gate]) {
    folder in
    let refused = try oneGate("test", "--check", "src/rule", in: folder)
    #expect(refused.end == .exited(1), "\(refused.log)")
    #expect(
      refused.log.contains(
        "src/a:2: planted\neach line above holds what planted takes: "),
      "\(refused.log)")
    #expect(
      refused.log.contains(
        "gate: src/rule alone, on this machine and in no container: it runs whatever passed, no pass is recorded, and"
      ),
      "\(refused.log)")

    try write(["src/a": "1\n"], in: folder)
    let left = "not run: the check build, which stands before src/rule and may build what it takes"
    let docs = "not run: the part docs, with its checks"
    for _ in 1...2 {
      let passed = try oneGate("test", "--check", "src/rule", in: folder)
      #expect(passed.end == .exited(0), "\(passed.log)")
      // the second time too, as no pass is kept
      #expect(passed.log.contains("src: rule passed"), "\(passed.log)")
      #expect(
        passed.log.contains(
          "gate: \(left), so what the check takes from there is what an earlier run left\n"),
        "\(passed.log)")
      #expect(
        passed.log.hasSuffix(
          "s: no pass is recorded, and the standard was not looked at: one-gate standard looks at it; \(left); \(docs)"
        ), "\(passed.log)")
    }
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/ran"))

    let names =
      ": the part src has the checks src/build, src/away, src/rule, src/later, and the step src/unit"
    let ofTheStandard =
      "; a rule of the standard is no check of a part: one-gate standard looks at it"
    for (words, why) in [
      (
        ["--step", "src/rule"],
        "src/rule is a check and no step: run one-gate test --check src/rule"
      ),
      (
        ["--step", "src/rule", "--filter", "a"],
        "src/rule is a check and no step: run one-gate test --check src/rule, with no --filter, which picks among the "
          + "tests of a step alone"
      ),
      (
        ["--check", "src/unit"],
        "src/unit is a step and no check: run one-gate test --step src/unit"
      ),
      (
        ["--check", "src/unit", "--filter", "a b"],
        "src/unit is a step and no check: run one-gate test --step src/unit --filter 'a b'"
      ),
      (["--step", "src/rul"], "one-gate.json has no step src/rul\(names)"),
      (["--check", "src/rul"], "one-gate.json has no check src/rul\(names)\(ofTheStandard)"),
      (["--check", "src"], "one-gate.json has no check src\(names)\(ofTheStandard)"),
      (
        ["--check", "stop-says-why"],
        "one-gate.json has no check stop-says-why: write it as <part>/<check>, of one of the parts src, docs"
          + ofTheStandard
      ),
      (
        ["--check", "src/away"],
        "the check src/away runs on \(other) alone, and this is \(other == "linux" ? "macOS" : "linux")"
      ),
      (["--check"], "or --check <part>/<check>, or --all and its own, and was given --check"),
    ] {
      let said = try attemptInOneLog([try besideTheTests("one-gate"), "test"] + words, in: folder)
      #expect(said.end == .exited(1), "\(words)")
      #expect(said.log.hasSuffix(why), "\(said.log)")
    }
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/ran"))
  }
}

/// What it is refused for stands in one-gate.json and the files, so its writer is told before anything of the gate runs,
/// by the words of the check itself, and before a pass of an earlier run is looked at.
@Test(arguments: [
  (
    file: "logo.png", bytes: Data([0x89, 0x50, 0xFF, 0x00]),
    why: "is no text in UTF-8"
  ),
  // one byte more than mostBytesOfALine, which no other package is given
  (
    file: "long.txt", bytes: Data(repeating: UInt8(ascii: "a"), count: (16 << 20) + 1),
    why:
      "has more than 16777216 bytes on line 1, the most that are read of one, as a line is judged whole"
  ),
])
func aRefuseLinesAmongFilesWhoseLinesCannotBeJudgedIsRefusedBeforeTheFirstCheck(
  file: String, bytes: Data, why: String
) throws {
  try inRepository([
    "src/a": "1\n", ".gitignore": "ran\n",
    "one-gate.json": describedGate(
      describedStep("unit", "echo unit >> ran"),
      checks: [describedCheck("build", "echo build >> ran"), lines("rule", among: "src")]),
  ]) { folder in
    let met = try oneGate("test", in: folder)
    #expect(met.end == .exited(0), "\(met.log)")
    #expect(met.log.contains("src: passed build rule unit"), "\(met.log)")
    let ran = "\(folder)/ran"
    try FileManager.default.removeItem(atPath: ran)
    try bytes.write(to: URL(fileURLWithPath: "\(folder)/src/\(file)"))
    let words =
      "/src/\(file) \(why)\nwhether the files above hold what planted takes cannot be told: name the files it "
      + "is of by their \"endings\", or these in \"except\""
    for asked in [["standard"], ["test"]] {
      let refused = try attemptInOneLog([try besideTheTests("one-gate")] + asked, in: folder)
      #expect(refused.end == .exited(1), "\(refused.log)")
      #expect(refused.log.contains(words), "\(refused.log)")
      #expect(
        refused.log.contains(
          "the \"refuse-lines\" of src/rule reads files whose lines cannot be judged:"),
        "\(refused.log)")
      #expect(!refused.log.contains("passed"), "\(refused.log)")
      #expect(!refused.log.contains("skipped"), "\(refused.log)")
    }
    #expect(!FileManager.default.fileExists(atPath: ran))
    let itself = try oneGate("test", "--check", "src/rule", in: folder)
    #expect(itself.end == .exited(1))
    #expect(itself.log.contains(words), "\(itself.log)")
  }
}

/// The first gate of a repository just made runs before its first commit, with an origin that has no branch yet.
@Test func theGateRunsBeforeTheFirstCommit() throws {
  try inFolder { folder in
    try git(["init", "--quiet", "--bare", "origin"], in: folder)
    try git(["init", "--quiet", "--initial-branch=main", "new"], in: folder)
    let new = "\(folder)/new"
    try git(["remote", "add", "origin", "\(folder)/origin"], in: new)
    try write(
      ["src/a": "1", "one-gate.json": describedGate(describedStep("unit", "true"))], in: new)
    let ran = try oneGate("test", in: new)
    #expect(ran.end == .exited(0), "\(ran.log)")
    #expect(ran.log.contains("src: passed unit"), "\(ran.log)")
  }
}

@Test func thisMachinesPassOfTheFilesAsTheyAreIsAskedFor() throws {
  try inRepository(["src/a": "1", "one-gate.json": describedGate(describedStep("unit", "true"))]) {
    folder in
    let none = try oneGate("passed", "--here", in: folder)
    #expect(none.end == .exited(1))
    #expect(none.log.contains("recorded no pass of every step for the files as they are"))
    let all = try oneGate(
      "test", "--all", in: folder, environment: ["ONE_GATE_CONTAINER": "a test"])
    #expect(all.end == .exited(0), "\(all.log)")
    let passed = try oneGate("passed", "--here", in: folder)
    #expect(passed.end == .exited(0), "\(passed.log)")
    try write(["src/a": "2"], in: folder)
    let changed = try oneGate("passed", "--here", in: folder)
    #expect(changed.end == .exited(1), "\(changed.log)")
  }
}

/// What a run by hand leaves out is said before its steps and again with its pass, as the end alone may be read: each other
/// part that runs on this system, its checks with it, as a step here may take what one of them builds, which an earlier
/// run then left.
@Test func aRunByHandSaysThePartsItLeavesOut() throws {
  let other = GateSystem.current == .linux ? "macOS" : "linux"
  try inRepository([
    "src/a": "1",
    "one-gate.json": """
    {
      "systems": ["linux", "macOS"],
      "parts": [
        {
          "part": "src",
          "steps": [
    \(describedStep("unit", "true"))
          ]
        },
        {
          "part": "server",
          "checks": [
    \(describedCheck("server-build", "true"))
          ],
          "steps": [
    \(describedStep("api", "true"))
          ]
        },
        {
          "part": "docs",
          "steps": [
    \(describedStep("links", "true"))
          ]
        },
        {
          "part": "app",
          "only-on": "\(other)",
          "steps": [
    \(describedStep("ui", "true"))
          ]
        }
      ]
    }

    """,
  ]) { folder in
    let one = try oneGate("test", "--step", "src/unit", in: folder)
    #expect(one.end == .exited(0), "\(one.log)")
    let leftOut = ", so what a step here takes from one of them is what an earlier run left"
    let two = "gate: not run: the parts server, docs, with their checks" + leftOut
    #expect(one.log.contains(two), "\(one.log)")
    let again =
      "the standard was not looked at: one-gate standard looks at it; not run: the parts server, docs, with their checks"
    #expect(one.log.hasSuffix(again), "\(one.log)")
    #expect(!one.log.contains("docs, app"), "\(one.log)")
    let parts = try oneGate("test", "src", in: folder)
    #expect(parts.log.contains(two), "\(parts.log)")
    #expect(parts.log.hasSuffix(again), "\(parts.log)")
    let both = try oneGate("test", "src", "server", in: folder)
    #expect(
      both.log.contains("gate: not run: the part docs, with its checks" + leftOut),
      "\(both.log)")
    let all = try oneGate("test", "src", "server", "docs", in: folder)
    #expect(!all.log.contains("not run: the part"), "\(all.log)")
  }
}

/// No tool can tell a message that says what holds from one that says what was broken, so format names each stop it
/// wrote, for its writer to read.
@Test func formatNamesEachStopItWroteWhereItNowStandsWithItsMessage() throws {
  let source = """
    func f(a: Bool, b: Bool) -> Int {
      let c   = [1,
        2]
      precondition(a, "a holds")
      let d = b ? c[0] : preconditionFailure("left to its writer")
      if d == 3 { preconditionFailure("three was found") }
      return d
    }

    """
  try inRepository([
    "src/a.swift": source, "src/b.swift": "let  b = 1\n",
    "one-gate.json": describedGate(describedStep("unit", "true")),
  ]) { folder in
    let format = try oneGate("format", in: folder)
    #expect(format.end == .exited(0))
    #expect(
      format.log == """
        gate: src/a.swift:6: written as a fatalError, its message carried over: "a holds"
        gate: src/a.swift:8: written as a fatalError, its message carried over: "three was found"
        gate: each place above was a precondition or preconditionFailure, whose message a release build does not print. \
        Many such messages say what holds, as they stood beside a condition. A crash now prints each, so each has to say \
        what was found broken: read each, and reword one that says what holds, as "a bitmap context makes its image" \
        becomes "Core Graphics made no image of a bitmap context"
        gate: changed during this run, by the layout or by another's save: src/a.swift src/b.swift
        \(lastOfAFormat)
        """)
    let left = try String(contentsOfFile: "\(folder)/src/a.swift", encoding: .utf8)
      .split(separator: "\n", omittingEmptySubsequences: false)
    #expect(left[5] == "  guard a else { fatalError(\"a holds\") }")
    #expect(left[7] == "  if d == 3 { fatalError(\"three was found\") }")

    try write(["src/b.swift": "let  b = 2\n"], in: folder)
    let again = try oneGate("format", in: folder)
    #expect(
      again.log
        == "gate: changed during this run, by the layout or by another's save: src/b.swift\n\(lastOfAFormat)"
    )
  }
}

/// A repository of `src/a.swift` and `src/b.swift`, each with a stop in lines swift-format would lay out, and a PATH on
/// which swift-format is `script` as it lays them out, and finds nothing as a linter.
private func withStopsToLayOut<Result>(
  bySwiftFormat script: String,
  _ work: (_ folder: String, _ environment: [String: String]) throws -> Result
) throws -> Result {
  try inRepository([
    "src/a.swift": aStopToLayOut, "src/b.swift": aStopToLayOut,
    "one-gate.json": describedGate(describedStep("unit", "true")),
  ]) { folder in
    let programs = "\(folder)/../programs"
    let asALinter = "case \"$*\" in 'format lint '*) exit ;; esac"
    try write(["swift": "#!/bin/sh\n\(asALinter)\n\(script)\n"], in: programs)
    try makeExecutable("\(programs)/swift")
    let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
    return try work(folder, ["PATH": "\(programs):\(path)"])
  }
}

private let aStopToLayOut = "let a = [1,\n  2]\nprecondition(a.isEmpty, \"x\")\n"
private let aStopNotLaidOut = "let a = [1,\n  2]\nguard a.isEmpty else { fatalError(\"x\") }\n"

/// `src/a.swift` and `src/b.swift` as they stand.
private func filesWithStops(in folder: String) throws -> [String] {
  try ["a", "b"].map { try String(contentsOfFile: "\(folder)/src/\($0).swift", encoding: .utf8) }
}

/// The next run finds the stop, as nobody may read what a run says that a signal ends.
@Test func aSignalInTheLayoutLeavesEachFileWithAStopAsItWas() throws {
  try withStopsToLayOut(bySwiftFormat: "kill -TERM $PPID; exec sleep 900") { folder, path in
    let ended = try oneGate("format", in: folder, environment: path)
    #expect(ended.end == .exited(128 + SIGTERM), "\(ended.log)")
    #expect(!ended.log.contains("written as a fatalError"), "\(ended.log)")
    #expect(try filesWithStops(in: folder) == [aStopToLayOut, aStopToLayOut])
  }
}

/// The signal is the one of a reader that is gone, raised as the first file's stop is named: swift-format ends once the
/// reader has closed the pipe. perl gives the signal its default back, as a service of systemd's starts with it ignored
/// and a shell cannot take it back.
@Test func aSignalBetweenTwoFilesWithAStopLeavesTheSecondAsItWas() throws {
  let untilTheReaderIsGone = """
    for _ in $(seq 6000); do [ -e .git/gone ] && exit 0; sleep 0.05; done
    echo "the reader did not go" >&2; exit 1
    """
  try withStopsToLayOut(bySwiftFormat: untilTheReaderIsGone) { folder, environment in
    let path = try #require(environment["PATH"])
    let script = """
      mkfifo .git/pipe
      sh -c 'exec 3<.git/pipe; exec 3<&-; : >.git/gone' &
      perl -e '$SIG{PIPE} = "DEFAULT"; exec @ARGV or die "exec: $!"' "$0" format >.git/pipe; status=$?
      wait; exit $status
      """
    let ended = try attemptInOneLog(
      ["env"] + onThisMachine() + ["PATH=\(path)", "sh", "-c", script]
        + ["\(try folderOfOneGate())/one-gate"], in: folder)
    #expect(ended.end == .exited(128 + SIGPIPE), "\(ended.log)")
    #expect(try filesWithStops(in: folder) == [aStopNotLaidOut, aStopToLayOut])
  }
}

/// An editor or another agent may save a file while the others are laid out.
@Test func aFileWithAStopThatIsChangedDuringTheLayoutKeepsTheChange() throws {
  let change = "let late = 1\n"
  try withStopsToLayOut(bySwiftFormat: "echo 'let late = 1' >>src/b.swift") { folder, path in
    let refused = try oneGate("format", in: folder, environment: path)
    #expect(refused.end == .exited(1), "\(refused.log)")
    #expect(
      refused.log.contains("gate: src/b.swift was changed while swift-format ran"),
      "\(refused.log)")
    #expect(try filesWithStops(in: folder) == [aStopNotLaidOut, aStopToLayOut + change])
  }
}

/// It is no file OneGate may not read, which would end the run before the other languages and one-gate.json are laid out.
@Test func aFileWithAStopThatIsTakenAwayDuringTheLayoutIsToldAsThat() throws {
  try withStopsToLayOut(bySwiftFormat: "rm src/b.swift") { folder, path in
    let description = "\(folder)/one-gate.json"
    let laidOut = try String(contentsOfFile: description, encoding: .utf8)
    try write(["one-gate.json": "\(laidOut)\n\n"], in: folder)
    let refused = try oneGate("format", in: folder, environment: path)
    #expect(refused.end == .exited(1), "\(refused.log)")
    #expect(
      refused.log.contains("gate: src/b.swift was taken away while swift-format ran"),
      "\(refused.log)")
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/src/b.swift"))
    #expect(try String(contentsOfFile: description, encoding: .utf8) == laidOut)
  }
}

/// So is a stylesheet that swift-format's run outlives: the files of the languages after it are laid out.
@Test func aStylesheetTakenAwayBeforeBiomeReadsItLeavesTheOtherLanguagesLaidOut() throws {
  try withStopsToLayOut(bySwiftFormat: "rm src/a.css") { folder, path in
    let description = "\(folder)/one-gate.json"
    let laidOut = try String(contentsOfFile: description, encoding: .utf8)
    try write(["one-gate.json": "\(laidOut)\n\n", "src/a.css": "a{}\n"], in: folder)
    let refused = try oneGate("format", in: folder, environment: path)
    #expect(refused.end == .exited(1), "\(refused.log)")
    #expect(
      refused.log.contains("gate: src/a.css was taken away before Biome read it"),
      "\(refused.log)")
    #expect(try String(contentsOfFile: description, encoding: .utf8) == laidOut)
  }
}

/// What it had laid out by then is not known, and the next run finds each stop.
@Test func aSwiftFormatThatIsKilledLeavesEachFileWithAStopAsItWas() throws {
  try withStopsToLayOut(bySwiftFormat: "kill -KILL $$") { folder, path in
    let killed = try oneGate("format", in: folder, environment: path)
    #expect(killed.end == .exited(1), "\(killed.log)")
    #expect(
      killed.log.contains("swift-format crashed, and ended with"),
      "\(killed.log)")
    #expect(!killed.log.contains("written as a fatalError"), "\(killed.log)")
    #expect(try filesWithStops(in: folder) == [aStopToLayOut, aStopToLayOut])
  }
}

/// A repository of more Swift files than a shell's soft limit lets one program open at once, as swift-format opens each
/// in one call, with a step that says the limit it is given. Each file ends with `end`.
private func inARepositoryOfManySwiftFiles(
  endingWith end: String = "", _ work: (String) throws -> Void
) throws {
  var files = Dictionary(
    uniqueKeysWithValues: (1...200).map {
      ("src/Value\($0).swift", "let value\($0) = \($0)\n\(end)")
    })
  files["one-gate.json"] = describedGate(describedStep("unit", "ulimit -Sn > .git/limit"))
  try inRepository(files, work)
}

@Test func aRepositoryOfMoreSwiftFilesThanTheSoftLimitOfOpenFilesMeetsTheStandard() throws {
  try inARepositoryOfManySwiftFiles { folder in
    let format = try oneGate("format", in: folder, first: "ulimit -Sn 128")
    #expect(format.end == .exited(0), "\(format.log)")
    let ran = try oneGateOnAMachineOfItsOwn("test", in: folder, first: "ulimit -Sn 128")
    #expect(ran.end == .exited(0), "\(ran.log)")
    #expect(
      ran.log.hasPrefix("gate: one-gate "),
      "a limit raised is not told: \(ran.log)")
    // what one-gate starts inherits what it raised
    let limit = try String(contentsOfFile: "\(folder)/.git/limit", encoding: .utf8)
    #expect(try #require(Int(limit.trimmingCharacters(in: .newlines))) > 200)
  }
}

/// A file with a stop is laid out as its copy, and is not open beside it.
@Test func theStopsAreWrittenInAsManyFilesAsTheLayoutAloneCanOpen() throws {
  var files = Dictionary(
    uniqueKeysWithValues: (1...90).map { ("src/Value\($0).swift", "precondition(a, \"x\")\n") })
  files["one-gate.json"] = describedGate(describedStep("unit", "true"))
  try inRepository(files) { folder in
    let format = try oneGate("format", in: folder, first: "ulimit -n 128")
    #expect(format.end == .exited(0), "\(format.log)")
    #expect(format.log.components(separatedBy: ":1: written as a fatalError").count == 91)
  }
}

@Test func aFormatterThatCouldNotOpenAFileIsNotToldAsALayoutToMend() throws {
  try inARepositoryOfManySwiftFiles { folder in
    for command in ["standard", "format"] {
      // the hard limit too, so there is nothing to raise the soft one to
      let refused = try oneGate(command, in: folder, first: "ulimit -n 128")
      #expect(refused.end == .exited(1))
      #expect(
        refused.log.contains("error: Unable to open src/Value"),
        "\(refused.log)")
      #expect(
        refused.log.contains("swift-format could not open a file"),
        "\(refused.log)")
      #expect(
        refused.log.contains(
          "given 200 files, and a program of this run may hold 128 open at once"),
        "\(refused.log)"
      )
      #expect(
        !refused.log.contains("one-gate format rewrites"), "\(refused.log)")
      #expect(
        !refused.log.contains("mend what swift-format says above"),
        "\(refused.log)")
    }
  }
}

/// swift-format is given the copy of a file with a stop, in a folder that is gone once format ends.
@Test func whatSwiftFormatSaysOfAFileWithAStopNamesTheFileAndNoCopy() throws {
  try inARepositoryOfManySwiftFiles(endingWith: "precondition(a, \"x\")\n") { folder in
    let refused = try oneGate("format", in: folder, first: "ulimit -n 128")
    #expect(refused.end == .exited(1))
    #expect(
      refused.log.contains("error: Unable to open src/Value"), "\(refused.log)")
    let kept = try #require(refused.log.firstMatch(of: /all it printed: (.+)/)?.1)
    let printed = try String(contentsOfFile: String(kept), encoding: .utf8)
    #expect(printed.contains("error: Unable to open src/Value"), "\(printed)")
    #expect(!printed.contains("Unable to open /"), "\(printed)")
    #expect(!refused.log.contains("written as a fatalError"), "\(refused.log)")
  }
}

/// NSString's deletingLastPathComponent ends the process on a path of one letter, on Linux.
@Test(arguments: [
  (
    #"{"step": "unit", "run": ["a"], "in": "a", "always-runs": true, "fix": "b"}"#,
    #"the step src/unit runs in "a", which names no folder of the repository: it is a file at the root"#
  ),
  (
    #"{"step": "unit", "run": ["swift", "run", "judge"], "in": "e", "tested-by": ["tests"], "reads": ["e"], "fix": "b"}"#,
    "the step src/unit runs a program built from Package.swift and Sources, which its \"reads\" do not hold"
  ),
])
func aPathOfOneLetterInADescriptionIsReadAsAnyOther(step: String, says: String) throws {
  let gate = describedGate(step, checks: [describedCheck("tests", "true")])
  try inRepository([
    "one-gate.json": gate, "a": "", "e/kite": "", "Package.swift": "",
    "Sources/judge/main.swift": "",
  ]) { folder in
    let refused = try oneGate("systems", in: folder)
    #expect(refused.end == .exited(1), "\(refused.end): \(refused.log)")
    #expect(refused.log.contains(says), "\(refused.log)")
  }
}
