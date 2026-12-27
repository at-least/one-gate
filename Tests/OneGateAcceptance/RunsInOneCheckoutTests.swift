import Foundation
import OneGate
import OneGateFixtures
import Testing

/// A gate of one step, which writes a line to `$SAID/began` as it begins and one to `$SAID/ended` as it ends, and stands
/// between the two until the file `$SAID/go` is there, or the folder is gone with the test.
private let standing = describedGate(
  describedStep(
    "unit",
    "echo began >>$SAID/began; while test -d $SAID -a ! -e $SAID/go; do sleep 0.05; done; echo ended >>$SAID/ended"
  ))

/// One `one-gate test` of a checkout, whose step writes to `folder`.
private struct Run: ~Copyable {
  let program: Running
  let output: String

  init(_ words: [String], in checkout: String, as name: String, sayingIn folder: String) throws {
    output = "\(folder)/\(name)"
    let environment = ["SAID": folder, "ONE_GATE_CONTAINER": "a test"]
    program = try Running(
      try oneGateByItsName(givenBeside: environment) + ["test"] + words, in: checkout,
      environment: .ofThisProcess(adding: environment),
      output: .file(output), errors: .file(output))
  }
}

private func lines(of file: String) -> Int { said(in: file).split(separator: "\n").count }

private let waitsForTheCheckout = "one-gate: waiting for the checkout /"

/// The step of the first stands until the second is seen to wait, whatever form of `one-gate test` that is.
@Test(arguments: [[], ["--all"], ["src"], ["--step", "src/unit"]])
func aSecondRunInOneCheckoutBeginsOnceTheFirstHasEndedAndNamesIt(second words: [String]) throws {
  try inRepository(["src/a": "1", "one-gate.json": standing]) { folder in
    let there = "\(folder)/.git"
    let first = try Run(["--step", "src/unit"], in: folder, as: "first", sayingIn: there)
    try wait { lines(of: "\(there)/began") == 1 }
    let second = try Run(words, in: folder, as: "second", sayingIn: there)
    try wait { said(in: second.output).contains(waitsForTheCheckout) }
    #expect(lines(of: "\(there)/began") == 1)
    try write(["go": ""], in: there)
    let output = second.output
    #expect(try first.program.wait() == .exited(0), "\(said(in: "\(there)/first"))")
    #expect(try second.program.wait() == .exited(0), "\(said(in: output))")
    #expect(lines(of: "\(there)/ended") == 2)
    #expect(
      said(in: output).contains(
        #/\/\.git\/gate-run\.lock\): held since [^\n]*, by one-gate test --step src\/unit in \/[^\n]*it has been in the step src\/unit/#
      ), "\(said(in: output))")
    #expect(said(in: output).contains(#/one-gate: waited [0-9]+s for the checkout /#))
  }
}

/// Every file below `folder` with what it holds.
private func files(in folder: String) throws -> [String: String] {
  var held: [String: String] = [:]
  for path in try FileManager.default.subpathsOfDirectory(atPath: folder) {
    var isFolder: ObjCBool = false
    let file = "\(folder)/\(path)"
    // one that another process deleted since it was listed is held as gone
    let isThere = unsafe FileManager.default.fileExists(atPath: file, isDirectory: &isFolder)
    held[path] =
      !isThere
      ? "gone"
      : isFolder.boolValue
        ? "a folder" : try Data(contentsOf: URL(fileURLWithPath: file)).base64EncodedString()
  }
  return held
}

/// The run that is under way has the checkout and the gate's lock, and its step stands until the looks have ended. They
/// write nothing: no pass, no note here or on origin, no file.
@Test func theLooksBeforeATestAreMadeBesideAGateOfTheirCheckoutAndLeaveNothing() throws {
  let name = "test-\(UUID().uuidString)"
  defer { removeTheLock(ofTheGate: name) }
  let gate = standing.replacing("  \"parts\"", with: "  \"lock\": \"\(name)\",\n  \"parts\"")
  let checkout = [
    "src/a": "1", "one-gate.json": gate, "one-gate.Dockerfile": "FROM swift:6.4.3-trixie\n",
  ]
  try inRepository(checkout) { folder in
    // origin holds the first commit, which has no trailers
    let origin = "\(folder)/../origin"
    try git(["clone", "--quiet", "--bare", ".", origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    let there = "\(folder)/.git"
    let first = try Run(["src"], in: folder, as: "first", sayingIn: there)
    try wait { lines(of: "\(there)/began") == 1 }
    let before = (try files(in: folder), try files(in: origin))
    for words in [[], ["--all"]] {
      let looks = try attemptInOneLog(
        try oneGateByItsName() + ["look-before-test"] + words, in: folder)
      #expect(looks.end == .exited(0), "\(looks.log)")
      #expect(!looks.log.contains("waiting for"), "\(looks.log)")
    }
    let after = (try files(in: folder), try files(in: origin))
    #expect(Set(after.0.keys) == Set(before.0.keys))
    #expect(after.0.filter { before.0[$0.key] != $0.value }.keys.sorted() == [])
    #expect(after.1 == before.1)
    #expect(lines(of: "\(there)/ended") == 0)
    try write(["go": ""], in: there)
    #expect(try first.program.wait() == .exited(0), "\(said(in: "\(there)/first"))")
  }
}

/// Both steps stand at once before either may end.
@Test(arguments: ["worktree", "clone"])
func runsInTwoWorktreesOrTwoClonesOfOneRepositoryGoSideBySide(other kind: String) throws {
  try inRepository(["src/a": "1", "one-gate.json": standing]) { folder in
    let there = "\(folder)/.git"
    let other = "\(folder)/../other"
    try git(
      kind == "clone"
        ? ["clone", "--quiet", ".", other] : ["worktree", "add", "--quiet", "--detach", other],
      in: folder)
    let first = try Run(["src"], in: folder, as: "first", sayingIn: there)
    let second = try Run(["src"], in: other, as: "second", sayingIn: there)
    try wait { lines(of: "\(there)/began") == 2 }
    #expect(lines(of: "\(there)/ended") == 0)
    try write(["go": ""], in: there)
    #expect(try first.program.wait() == .exited(0), "\(said(in: "\(there)/first"))")
    #expect(try second.program.wait() == .exited(0), "\(said(in: "\(there)/second"))")
    #expect(!said(in: "\(there)/second").contains(waitsForTheCheckout))
  }
}

/// Killed with no cleanup, as by the machine for its memory, its step's program left behind.
@Test func aRunGoesOnWhoseCheckoutWasHeldByOneThatWasKilled() throws {
  try inRepository(["src/a": "1", "one-gate.json": standing]) { folder in
    let there = "\(folder)/.git"
    let first = try Run(["src"], in: folder, as: "first", sayingIn: there)
    try wait { lines(of: "\(there)/began") == 1 }
    let second = try Run(["src"], in: folder, as: "second", sayingIn: there)
    let output = second.output
    try wait { said(in: output).contains(waitsForTheCheckout) }
    _ = try first.program.stopByAKill()
    try wait { lines(of: "\(there)/began") == 2 }
    try write(["go": ""], in: there)
    #expect(try second.program.wait() == .exited(0), "\(said(in: output))")
  }
}

/// The try of a run nobody watches whose starter was killed before the try looked for it the first time: it runs nothing. A
/// number of another container names no process here, whatever it is, and keeps no run from its work.
@Test(arguments: [true, false])
func aTryWhoseStarterEndedBeforeItLookedRunsNothing(isOfHere: Bool) throws {
  try inRepository(["src/a": "1", "one-gate.json": standing]) { folder in
    let there = "\(folder)/.git"
    try write(["go": ""], in: there)
    // it has ended, and been waited for, by the time its number is read
    let ended = try #require(Int32(try answer(["sh", "-c", "echo $$"])))
    let value = try HolderForATry(process: ended).value
    // by env, as no program is started with the variable but the tries of a run
    let run = try attemptInOneLog(
      [
        "env", "ONE_GATE_HOLDS_THE_CHECKOUT=\(isOfHere ? value : "\(ended) another's")",
        try besideTheTests("one-gate"), "test", "--all",
      ], in: folder,
      environment: .ofThisProcess(adding: ["SAID": there, "ONE_GATE_CONTAINER": "a test"]),
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    let text = run.log
    #expect(lines(of: "\(there)/began") == (isOfHere ? 0 : 1), "\(text)")
    #expect(run.end == .exited(isOfHere ? 143 : 0), "\(text)")
    #expect(
      text.contains(
        isOfHere
          ? "gate: process \(ended), which held the checkout "
          : "gate: ONE_GATE_HOLDS_THE_CHECKOUT is \(ended) another's, which names no process of the container, "
      ),
      "\(text)")
    if isOfHere { #expect(text.contains(" for this run, has ended, so this one ends"), "\(text)") }
  }
}

#if os(Linux)
  /// Its starter is above it and holds the checkout, and the kernel's word on who started that one is empty here. That is
  /// taken for nobody's end, and for no leave to take the checkout: the try is refused with what was read, and runs nothing.
  @Test(.makesAMount)
  func aTryThatCannotReadWhichProcessesAreAboveItIsRefusedAndRunsNothing() throws {
    try inRepository(["src/a": "1", "one-gate.json": standing]) { folder in
      let there = "\(folder)/.git"
      try write(["go": "", "empty": ""], in: there)
      let script = """
        mount --bind "$2" /proc/$$/stat || exit 9
        ONE_GATE_HOLDS_THE_CHECKOUT="$$ $(readlink /proc/self/ns/pid)" "$1" test --all
        exit $?
        """
      let run = try attemptInOneLog(
        [
          "unshare", "--user", "--map-root-user", "--mount", "sh", "-c", script, "sh",
          try besideTheTests("one-gate"), "\(there)/empty",
        ], in: folder,
        environment: .ofThisProcess(adding: ["SAID": there, "ONE_GATE_CONTAINER": "a test"]),
        stoppingAfter: .seconds(secondsUntilATestGivesUp))
      let text = run.log
      #expect(run.end == .exited(1), "\(text)")
      #expect(lines(of: "\(there)/began") == 0, "\(text)")
      #expect(text.contains("/stat does not say which process started "), "\(text)")
      #expect(!text.contains("has ended"), "\(text)")
      #expect(!text.contains("takes the checkout for itself"), "\(text)")
    }
  }
#endif

/// Two clones of a gate with a "lock": the second is told of the first by the same lines.
@Test func aRunBesideAnotherOfTheSameGateIsToldWhichOneItWaitsFor() throws {
  let name = "test-\(UUID().uuidString)"
  defer { removeTheLock(ofTheGate: name) }
  let gate = standing.replacing("  \"parts\"", with: "  \"lock\": \"\(name)\",\n  \"parts\"")
  try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
    let there = "\(folder)/.git"
    try git(["clone", "--quiet", ".", "\(folder)/../other"], in: folder)
    let first = try Run(["src"], in: folder, as: "first", sayingIn: there)
    try wait { lines(of: "\(there)/began") == 1 }
    let second = try Run(["src"], in: "\(folder)/../other", as: "second", sayingIn: there)
    let output = second.output
    try wait { said(in: output).contains("one-gate: waiting for the lock of the gate \(name) (/") }
    #expect(lines(of: "\(there)/began") == 1)
    try write(["go": ""], in: there)
    #expect(try first.program.wait() == .exited(0))
    #expect(try second.program.wait() == .exited(0), "\(said(in: output))")
    #expect(
      said(in: output).contains(
        #/\.lock\): held since [^\n]*, by one-gate test src in \/[^\n]*\/repository, process [0-9]+/#
      ),
      "\(said(in: output))")
  }
}

/// Every run takes its checkout before the gate's "lock": where one took them the other way round, two runs could each hold
/// what the other waits for. The test holds the "lock", so the first run has its checkout and waits for that.
@Test func aRunThatWaitsForTheLockOfItsGateHoldsItsCheckoutAlready() throws {
  let name = "test-\(UUID().uuidString)"
  defer { removeTheLock(ofTheGate: name) }
  let gate = standing.replacing("  \"parts\"", with: "  \"lock\": \"\(name)\",\n  \"parts\"")
  for words in [["src"], ["--step", "src/unit"], ["--all"]] {
    try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
      let there = "\(folder)/.git"
      try write(["go": ""], in: there)
      let held = try takeTheLock(lockPath(ofTheGate: name))
      defer { close(held) }
      let first = try Run(words, in: folder, as: "first", sayingIn: there)
      try wait { said(in: "\(there)/first").contains("waiting for the lock of the gate \(name) ") }
      let second = try Run(["src"], in: folder, as: "second", sayingIn: there)
      try wait { said(in: "\(there)/second").contains("one-gate: waiting for ") }
      #expect(
        said(in: "\(there)/second").contains(waitsForTheCheckout),
        "\(words): \(said(in: "\(there)/second"))")
      #expect(flock(held, LOCK_UN) == 0)
      #expect(try first.program.wait() == .exited(0), "\(said(in: "\(there)/first"))")
      #expect(try second.program.wait() == .exited(0), "\(said(in: "\(there)/second"))")
    }
  }
}

/// It would wait for the run that waits for it.
@Test func aStepThatStartsTheGateOfItsOwnCheckoutIsRefusedAtOnceByItsName() throws {
  let gate = describedGate(describedStep("unit", "\"$GATE\" test --step src/unit"))
  try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
    let (end, text) = try attemptInOneLog(
      [try besideTheTests("one-gate"), "test", "src"], in: folder,
      environment: .ofThisProcess(adding: ["GATE": try besideTheTests("one-gate")]),
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    #expect(end == .exited(1), "\(text)")
    let refusal = "gate: this run would wait for itself for ever: the checkout /"
    #expect(text.contains(refusal), "\(text)")
    #expect(
      text.contains(
        #/is held by the run that started it, [^\n]* in the step src\/unit: take /#),
      "\(text)")
  }
}

#if os(Linux)
  /// Whether its holder's number is a number of here is not known then, and taken for no, it would wait for itself for ever.
  @Test(.makesAMount)
  func aStepsGateThatCannotReadWhatNumbersAreCountedByIsRefusedAndDoesNotWait() throws {
    let script =
      #"unshare --user --map-root-user --mount sh -c 'mount -t tmpfs none /proc/$$/ns && exec "$0" test --step src/unit' "$GATE""#
    let gate = describedGate(describedStep("unit", script))
    try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
      let (end, text) = try attemptInOneLog(
        [try besideTheTests("one-gate"), "test", "src"], in: folder,
        environment: .ofThisProcess(adding: ["GATE": try besideTheTests("one-gate")]),
        stoppingAfter: .seconds(secondsUntilATestGivesUp))
      #expect(end == .exited(1), "\(text)")
      #expect(text.contains("/proc/self/ns/pid was not read, as the system answered "), "\(text)")
    }
  }
#endif

#if os(Linux)
  /// What the look at the reads makes ready for its steps is made in the checkout too, so it holds that one from before then
  /// until its traced gate has ended, and gives way as that one is asked to.
  @Test(.startsAStrace) func aLookAtTheReadsHoldsTheCheckoutBeforeItInstallsAnything() throws {
    try inRepository([
      "src/a": "1", "one-gate.json": standing, "package.json": "{ \"type\": \"module\" }\n",
      "package-lock.json": "{ \"lockfileVersion\": 3, \"packages\": {} }\n",
      "a.js": "globalThis.a = 1;\n", ".gitignore": "node_modules/\n",
    ]) { folder in
      let there = "\(folder)/.git"
      let npm = "mkdir node_modules; cp package-lock.json node_modules/.package-lock.json"
      try write(["bin/npm": "#!/bin/sh\n\(npm)\n"], in: there)
      try makeExecutable("\(there)/bin/npm")
      let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
      let first = try Run(["--step", "src/unit"], in: folder, as: "first", sayingIn: there)
      try wait { lines(of: "\(there)/began") == 1 }
      let environment = ["SAID": there, "PATH": "\(there)/bin:\(path)"]
      let output = "\(there)/look"
      let look = try Running(
        try oneGateByItsName(givenBeside: environment) + ["reads", "--give-way"], in: folder,
        environment: .ofThisProcess(adding: environment), output: .file(output),
        errors: .file(output))
      try wait { said(in: output).contains(waitsForTheCheckout) }
      #expect(!FileManager.default.fileExists(atPath: "\(folder)/node_modules"))
      try write(["go": ""], in: there)
      #expect(try first.program.wait() == .exited(0), "\(said(in: "\(there)/first"))")
      try FileManager.default.removeItem(atPath: "\(there)/go")
      try wait { lines(of: "\(there)/began") == 2 }
      let third = try Run(["--step", "src/unit"], in: folder, as: "third", sayingIn: there)
      #expect(try look.wait() == .exited(143), "\(said(in: output))")
      #expect(said(in: output).contains(", so this one gives way and ends"), "\(said(in: output))")
      try write(["go": ""], in: there)
      #expect(try third.program.wait() == .exited(0), "\(said(in: "\(there)/third"))")
      #expect(
        said(in: "\(there)/third").contains(
          #/held since [^\n]*, by [^\n]*one-gate reads --give-way in \/[^\n]*it has been in the traced run of the gate \(there, in the step src\/unit\)/#
        ), "\(said(in: "\(there)/third"))")
    }
  }
#endif

/// Of a run that gives way a person's run waits for the checkout: that one is not to wait hours for it.
@Test func aRunThatGivesWayDoesSoForOneThatWaitsForItsCheckout() throws {
  try inRepository(["src/a": "1", "one-gate.json": standing]) { folder in
    let there = "\(folder)/.git"
    let first = try Run(["--all", "--give-way"], in: folder, as: "first", sayingIn: there)
    try wait { lines(of: "\(there)/began") == 1 }
    let second = try Run(["src"], in: folder, as: "second", sayingIn: there)
    #expect(try first.program.wait() == .exited(143), "\(said(in: "\(there)/first"))")
    #expect(
      said(in: "\(there)/first").contains(
        #/gate: another run waits for the checkout [^\n]*, so this one gives way and ends/#))
    try write(["go": ""], in: there)
    #expect(try second.program.wait() == .exited(0), "\(said(in: "\(there)/second"))")
  }
}

/// One waits for its checkout and one in a clone for its "lock", both by the time it cleans up: its step goes on for two
/// seconds then, in which each of the two would be seen. A second SIGTERM would end it with its cleanup left undone.
@Test func aRunThatGivesWayToTwoAtOnceIsEndedOnce() throws {
  let name = "test-\(UUID().uuidString)"
  defer { removeTheLock(ofTheGate: name) }
  let script = """
    test ! -e $SAID/go || exit 0
    trap 'until grep -qs "waiting for the checkout" $SAID/second && grep -qs "waiting for the lock" $SAID/third
      do sleep 0.05; done; sleep 2; touch $SAID/go; exit 1' TERM
    echo began >>$SAID/began
    while test -d $SAID; do sleep 0.05; done
    """
  let gate = describedGate(describedStep("unit", script)).replacing(
    "  \"parts\"", with: "  \"lock\": \"\(name)\",\n  \"parts\"")
  try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
    let there = "\(folder)/.git"
    try git(["clone", "--quiet", ".", "\(folder)/../other"], in: folder)
    let first = try Run(["--all", "--give-way"], in: folder, as: "first", sayingIn: there)
    try wait { lines(of: "\(there)/began") == 1 }
    let second = try Run(["src"], in: folder, as: "second", sayingIn: there)
    let third = try Run(["src"], in: "\(folder)/../other", as: "third", sayingIn: there)
    #expect(try first.program.wait() == .exited(143), "\(said(in: "\(there)/first"))")
    let output = said(in: "\(there)/first")
    #expect(
      output.components(separatedBy: ", so this one gives way and ends").count == 2, "\(output)")
    let last = try #require(output.split(separator: "\n").last)
    #expect(last.hasPrefix("gate: ended by SIGTERM, exit status 143, "), "\(output)")
    #expect(last.contains("Deleted: the run's temporary folder "), "\(output)")
    #expect(try second.program.wait() == .exited(0), "\(said(in: "\(there)/second"))")
    #expect(try third.program.wait() == .exited(0), "\(said(in: "\(there)/third"))")
  }
}

/// As in a sandbox that may read the git folder and not write there. A folder in the file's place is refused to everyone,
/// where a mark that forbids to write is none for a container's root.
@Test(arguments: [[], ["src"], ["--step", "src/unit"]])
func aRunThatCannotHoldItsCheckoutSaysByWhichFile(words: [String]) throws {
  try inRepository(["src/a": "1", "one-gate.json": standing]) { folder in
    try write(["gate-run.lock/.keep": ""], in: "\(folder)/.git")
    let ran = try attemptInOneLog(
      [try besideTheTests("one-gate"), "test"] + words, in: folder,
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    #expect(ran.end == .exited(1))
    #expect(
      ran.log.contains(
        #/gate: cannot open \/[^\n]*\/\.git\/gate-run\.lock, by which the checkout \/[^\n]* is held: [^\n]*so that no other works in it meanwhile: where it runs in a sandbox, let it write there/#
      ),
      "\(ran.log)")
  }
}
