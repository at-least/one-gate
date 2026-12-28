import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// Of a tree that has no pass.
private let nothingRecorded = RecordBefore(tree: "", lines: 0)

/// The whole run whose two runs end as given, and how many of them began; each printed `printed`.
/// A run that has a place in `stopped` says that it stopped there.
private func ran(
  _ ends: [End], stopped: [WhereAGateStopped] = [], printing printed: String = "gate: failed at p/a"
) throws -> (run: WholeRun, began: Int) {
  try inFolder { folder in
    try write(["log": "\(printed)\n"], in: folder)
    var began = 0
    let run = try wholeRun(by: "one-gate", recordBefore: nothingRecorded) { _, _ in
      began += 1
      return GateRun(
        end: ends[began - 1], log: "\(folder)/log",
        stopped: stopped.dropFirst(began - 1).first ?? .nowhereItNames)
    }
    return (run, began)
  }
}

/// A first run that hung until its bound is not given as long again. A second one is told by how it ended, and kept by the
/// same words as the first, as those of its end hold numbers of processes.
@Test func theBoundIsNamedOfTheFirstRunAloneAndEndsTheWholeRun() throws {
  let first = try ran([.pastItsBound(of: 9)])
  #expect(first.began == 1)
  #expect(first.run.end == .failed(at: "its bound of 9 s, where it was ended"))
  #expect(first.run.failures.map(\.told) == ["its bound of 9 s, where it was ended"])

  let second = try ran(
    [
      .exited(1),
      .stoppedByThisProcess(
        Stop(
          after: .seconds(9), isKilled: true,
          mayStillRun: MayStillRun(program: 7, groups: [.init(number: 7)]))),
    ], stopped: [.parts(["failed at p/a"])])
  #expect(second.began == 2)
  #expect(second.run.end == first.run.end)
  let told = second.run.failures.map(\.told)
  #expect(told.first == "failed at p/a")
  #expect(
    told.last?.hasPrefix("no step it names, as it ended with its stop past its bound of 9 s: ")
      == true,
    "\(told)")
  #expect(told.last?.contains("group 7 was still there ") == true, "\(told)")
}

/// What failed is compared with a later commit's by this, so it names neither the file nor the error.
@Test func aRunThatNamedNoStepAndWhoseOutputCannotBeReadIsKeptAsThat() throws {
  let run = try wholeRun(by: "one-gate", recordBefore: nothingRecorded) { _, _ in
    GateRun(end: .exited(1), log: "/none/log", stopped: .nowhereItNames)
  }
  #expect(run.end == .failed(at: "no step it names, and what it printed could not be read"))
}

/// A log that cannot be deleted is an error, and no log kept unseen.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root writes in a folder whatever its rights, so nothing there is refused: run this test as another user"
  ))
func anOldLogThatCannotBeDeletedIsAnError() throws {
  try inFolder { folder in
    let logs = "\(folder)/logs"
    try write(["old.txt": "1", "new.txt": "1"], in: logs)
    let long = Date().addingTimeInterval(-365 * 24 * 3600)
    try FileManager.default.setAttributes(
      [.modificationDate: long], ofItemAtPath: "\(logs)/old.txt")
    func permit(_ mode: Int) throws {
      try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: logs)
    }
    try permit(0o555)
    #expect(throws: CocoaError.self) { try removeOldLogs(in: logs, now: Date()) }
    try permit(0o755)
    try removeOldLogs(in: logs, now: Date())
    #expect(try FileManager.default.contentsOfDirectory(atPath: logs) == ["new.txt"])
  }
}

/// Another run of the machine deletes an old log after this one has listed it, before it is asked its age and before it is
/// deleted itself: neither ends a run, and each is said.
@Test func anOldLogAnotherRunDeletesAtTheSameMomentEndsNoRun() throws {
  try inFolder { folder in
    let logs = "\(folder)/logs"
    let long = Date().addingTimeInterval(-365 * 24 * 3600)
    for isAskedFirst in [true, false] {
      try write(["old.txt": "1"], in: logs)
      var said: [Line] = []
      try deleteOldLogs(
        in: logs,
        modified: { log in
          try FileManager.default.removeItem(atPath: log)
          return isAskedFirst ? try modificationDate(of: log) : long
        }, say: { said.append($0) })
      #expect(said.count == 1)
      #expect("\(said)".contains("another run deleted an old log of \(logs)"), "\(said)")
    }
    // any other error is one
    try write(["old.txt": "1"], in: logs)
    #expect(throws: Refused.self) {
      try deleteOldLogs(in: logs, modified: { _ in throw Refused("no") }, say: { _ in })
    }
  }
}

/// A second run begun in the same second as the first keeps the first one's log, each told by its own path.
@Test func twoRunsOfOneSecondKeepALogEach() throws {
  try inFolder { folder in
    // more runs than seconds may go by between them
    let runs = try (1...4).map { number in
      try runOfAGate(
        ["sh", "-c", "echo run \(number)"], of: "app", in: folder, logs: folder, say: { _ in })
    }
    #expect(Set(runs.map(\.log)).count == 4, "\(runs.map(\.log))")
    #expect(
      try runs.map { try String(contentsOfFile: $0.log, encoding: .utf8) }
        == (1...4).map { "run \($0)\n" })
  }
}

/// A second run that begins and ends after the first one has its log's name, and before the first one's program starts,
/// takes another name, so neither has the output of the other, nor where the other stopped.
@Test func aRunThatBeginsBeforeAnotherOfItsSecondStartsItsProgramHasALogOfItsOwn() throws {
  try inFolder { folder in
    let now = Date()
    func stop(of number: Int) -> WhereAGateStopped { .parts(["failed at p/of-run-\(number)"]) }
    func run(_ number: Int, say: (Line) -> Void) throws -> GateRun {
      let itsStop = "\(folder)/stop-\(number)"
      try stop(of: number).write(to: itsStop)
      return try runOfAGate(
        ["sh", "-c", "echo run \(number); cp \"$0\" \"$\(whereItStoppedVariable)\"", itsStop],
        of: "app", in: folder, logs: folder, now: now, say: say)
    }
    var second: Result<GateRun, any Error>?
    var logsAsItBegan: [String] = []
    let first = try run(1) { _ in
      if second != nil { return }
      logsAsItBegan = (try? names(inFolder: folder).filter { $0.hasSuffix(".txt") }) ?? []
      second = Result { try run(2) { _ in } }
    }
    let runs = [first, try #require(second).get()]
    #expect(logsAsItBegan.count == 1, "the log stands before it is told: \(logsAsItBegan)")
    #expect(runs[1].log == "\(first.log.dropLast(".txt".count))-2.txt")
    #expect(
      try runs.map { try String(contentsOfFile: $0.log, encoding: .utf8) } == [
        "run 1\n", "run 2\n",
      ])
    #expect(runs.map(\.stopped) == [stop(of: 1), stop(of: 2)])
  }
}

/// Any other error than that a file of the name stands ends the run, with no other name tried and no gate started.
@Test func aLogThatCannotBeMadeEndsTheRunBeforeItsGateStarts() throws {
  try inFolder { folder in
    var said: [Line] = []
    let refused = #expect(throws: Refused.self) {
      try runOfAGate(
        ["touch", "\(folder)/started"], of: "app", in: folder, logs: "\(folder)/none",
        say: { said.append($0) })
    }
    let told = "\(try #require(refused))"
    #expect(told.hasPrefix("\(folder)/none/app-"), "\(told)")
    #expect(told.contains("-again.txt, "), "\(told)")
    #expect(told.contains(systemsWords(of: ENOENT)), "\(told)")
    #expect(said.isEmpty, "\(said)")
    #expect(try names(inFolder: folder).isEmpty)
  }
}

/// The failure that is told would be lost with an error, so that git lists none is said in the list's place.
@Test func aFailureIsToldThoughTheCommitThatPassedLastIsGone() throws {
  try inRepository(["a": "0"]) { folder in
    let gone = String(repeating: "1", count: 40)
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    let said = commitsSaid(since: gone, to: tip, in: folder, none: "none")
    #expect(said.contains("git cannot list them: "), "\(said)")
  }
}

/// Of 31 commits the oldest may be the one that broke it, so a list that is cut says so.
@Test func aListOfCommitsThatIsCutSaysHowTheOlderOnesAreSeen() throws {
  try inRepository(["a": "0"]) { folder in
    func tip() throws -> String { try gitAnswer(["rev-parse", "HEAD"], in: folder) }
    let passed = try tip()
    for number in 1...31 {
      try git(["commit", "--quiet", "--allow-empty", "--message", "number \(number)"], in: folder)
      if number < 30 { continue }
      let said = commitsSaid(since: passed, to: try tip(), in: folder, none: "none")
      let commits = "\(passed)..\(try tip())"
      let older =
        "\n(older ones are left out, as 30 are named at the most: git log --oneline \(commits) in \(folder) lists them all)"
      #expect(said.hasSuffix(older) == (number > 30), "\(said)")
      #expect("\(said)\n".contains(" number 1\n") == (number == 30), "\(said)")
      #expect(said.count { $0 == "\n" } == (number > 30 ? 31 : 30), "\(said)")
    }
  }
}

/// A program that keeps the last 4,000 bytes alone of what is said, as one that sends them on in a message does, has all that
/// a mend begins with: the list of the commits, which is long after many days with no pass, stands before it.
@Test func aLongListOfCommitsPushesNothingOutOfTheEndOfAMessage() throws {
  try inRepository(["a": "0"]) { folder in
    func tip() throws -> String { try gitAnswer(["rev-parse", "HEAD"], in: folder) }
    let passed = try tip()
    for number in 1...40 {
      let subject = "number \(number) \(String(repeating: "of a long subject ", count: 6))"
      try git(["commit", "--quiet", "--allow-empty", "--message", subject], in: folder)
    }
    let commits = commitsSaid(since: passed, to: try tip(), in: folder, none: "none")
    #expect(commits.utf8.count > 3500)
    let log = "\(folder)/log"
    try write(["log": "the test began\nerror: 1 is not 2\n"], in: folder)
    let run = try wholeRun(by: "one-gate", recordBefore: nothingRecorded) { _, _ in
      GateRun(end: .exited(1), log: log, stopped: .parts(["failed at p/a"]))
    }
    let told = message(
      of: run, named: "A run", inPlaceOfAMend: nil, also: "It is noted.", commits: commits)
    let kept = String(decoding: told.utf8.suffix(4000), as: UTF8.self)
    for wanted in [
      "error: 1 is not 2", "failed at p/a", "Mend it before new work: ", "It is noted.",
    ] {
      #expect(kept.contains(wanted), "\(kept)")
    }
    #expect(told.hasPrefix(commits), "\(told)")
    #expect(told.split(separator: "\n").last == Substring(lineOfTheFiles(run.logs)), "\(told)")
  }
}

/// A step's line in what a run printed may read like the gate's own: where the gate said itself where it stopped, that
/// alone says which steps failed, and so what runs once more. The second try is told those steps by name, and to run every
/// step where some may not have run in the first, or where what one did is judged by a run of all alone. It is told what
/// the record held before the first try, but where that try ran nothing for a pass.
@Test func theStepsThatFailedAreThoseTheGateItselfNamesAndTheSecondTryIsToldThem() throws {
  let everyStep: (words: [String], steps: [String]?) = (["one-gate", "test", "--all"], nil)
  try inFolder { folder in
    try write(["log": "gate: failed at planted/word\n"], in: folder)
    for (stopped, key, again) in [
      (
        .parts(["failed at p/a q/b"]), "failed at p/a q/b", (["one-gate", "test"], ["p/a", "q/b"])
      ),
      (
        .parts(["stopped at q/check", "failed at p/a"]), "stopped at q/check; failed at p/a",
        everyStep
      ),
      (.parts(["failed at p/a"], needARunOfAll: true), "failed at p/a", everyStep),
      (
        .parts(["failed at p/a"], isOfAnothersCrash: true),
        "failed at p/a, for the crash of another repository's test program",
        (["one-gate", "test"], ["p/a"])
      ),
      (
        .nowhereItNames, "no step it names, its last line: gate: failed at planted/word", everyStep
      ),
      (
        .afterItsLastPart(.folderLeft),
        "stopped at the end, after its last part, as a step left a folder that cannot be removed",
        everyStep
      ),
      (
        .atARecordedPass, "no step it names, its last line: gate: failed at planted/word", everyStep
      ),
    ] as [(WhereAGateStopped, String, (words: [String], steps: [String]?))] {
      var ran: [(words: [String], told: String?)] = []
      let run = try wholeRun(by: "one-gate", recordBefore: nothingRecorded) { words, variables in
        ran.append((words, variables[secondTryVariable]))
        return GateRun(
          end: .exited(1), log: "\(folder)/log", stopped: stopped)
      }
      #expect(run.end == .failed(at: key))
      #expect(ran.count == 2)
      #expect(ran.first?.words == ["one-gate", "test", "--all", "--note"])
      #expect(ran.first?.told == nil)
      #expect(ran.last?.words == again.words)
      let told = SecondTry(
        steps: again.steps,
        checks: stopped == .parts(["stopped at q/check", "failed at p/a"]) ? ["q/check"] : [],
        notCounted: stopped == .atARecordedPass ? nil : nothingRecorded,
        isInANewContainer: false)
      #expect(try ran.last?.told == told.value())
    }
  }
}

/// What the second try is told names a step that no part has: whether that one passes is not known, and the run is no
/// pass, though each step it did run passed. Nor is it one of the commit's failures: the gate names no step to the program
/// that started it, to which it names one that ran and failed. In a process of its own, whose environment names the file it says that in.
@Test func aSecondTryThatDoesNotRunAStepThatFailedIsNoPassAndNoFailureOfTheCommit() async {
  await #expect(processExitsWith: .success) {
    try inRepository(["a": "1"]) { folder in
      let part = Part("p") { (steps) throws(PartStopped) in try steps.step("unit") {} }
      let file = "\(folder)/../stopped"
      unsafe setenv(whereItStoppedVariable, file, 1)
      let fails = Part("p") { (steps) throws(PartStopped) in
        try steps.step("unit") { throw Refused("no") }
      }
      try #require(runGate([fails], repository: folder, run: .changed) { _ in } == 1)
      let named = try WhereAGateStopped.read(from: file)
      try #require(named == .parts(["failed at p/unit"]), "\(named)")
      for (failed, status, isInANewContainer) in [
        (["p/unit"], 0, false), (["p/gone", "p/unit"], 1, false), (["p/unit"], 0, true),
        (["p/gone", "p/unit"], 1, true),
      ] {
        try? FileManager.default.removeItem(atPath: file)
        var said: [Line] = []
        let ended = runGate(
          [part], repository: folder, run: .changed,
          secondTry: SecondTry(
            steps: failed, checks: [], notCounted: nil, isInANewContainer: isInANewContainer)
        ) { said.append($0) }
        try #require(ended == Int32(status), "\(said)")
        let isSaid = "\(said)".contains(
          "p/gone failed in the first try and did not run in this one")
        try #require(isSaid == (status == 1), "\(said)")
        let stopped = try WhereAGateStopped.read(from: file)
        try #require(stopped == .nowhereItNames, "\(stopped)")
      }
    }
  }
}

/// The variable is given with the words of its try alone: a person's or a script's run that has it is told so, as it would
/// record no pass.
@Test func aRunThatIsNoSecondTryIsRefusedWhatTellsOfOne() async {
  await #expect(processExitsWith: .success) {
    let ofSteps = SecondTry(
      steps: ["p/a", "q/b"], checks: [], notCounted: RecordBefore(tree: "t", lines: 2),
      isInANewContainer: false)
    let ofEveryStep = SecondTry(steps: nil, checks: [], notCounted: nil, isInANewContainer: false)
    let ofNone = SecondTry(steps: [], checks: [], notCounted: nil, isInANewContainer: false)
    let (all, changed) = (Asked(run: .all), Asked(run: .changed))
    for (value, asked) in [
      (try ofSteps.value(), all), (try ofEveryStep.value(), changed),
      (try ofNone.value(), changed), ("p/a", changed), ("", all),
      // it would record no pass, and be told that its files are not committed
      (try ofEveryStep.value(), Asked(run: .all, notes: true)),
    ] {
      unsafe setenv(secondTryVariable, value, 1)
      let refused = #expect(throws: Refused.self) { try SecondTry.ofThisRun(asked) }
      try #require("\(try #require(refused))".contains("env -u ONE_GATE_SECOND_TRY one-gate test"))
    }
    for (asked, told) in [(changed, ofSteps), (all, ofEveryStep)] {
      unsafe setenv(secondTryVariable, try told.value(), 1)
      let read = try SecondTry.ofThisRun(asked)
      try #require(read == told)
    }
  }
}

/// A run a signal, its bound or the machine ended says nothing sure of the commit, whichever of its two tries it was.
@Test func aFailureIsTheCommitsWhereTheGateEndedByItselfAtEachTry() throws {
  for (ends, isTheCommits) in [
    ([.exited(1), .exited(1)], true), ([.pastItsBound(of: 9)], false),
    ([.signaled(SIGKILL), .exited(1)], false), ([.exited(1), .signaled(SIGKILL)], false),
    ([.exited(1), .pastItsBound(of: 9)], false), ([.exited(137), .exited(137)], false),
  ] as [([End], Bool)] {
    for stopped in [WhereAGateStopped.parts(["failed at p/a"]), .look(.standard)] {
      let run = try ran(ends, stopped: [stopped, stopped]).run
      #expect(isOfTheCommit(run.failures) == isTheCommits, "\(ends) \(stopped)")
    }
  }
}

/// What the machine or the network may have stopped, at either try, asks for no mend of the commit, and what the commit
/// alone decides does.
@Test func aFailureIsTheCommitsWhereEachTryStoppedAtAPlaceTheCommitDecides() throws {
  let step = WhereAGateStopped.parts(["failed at p/a"])
  let ofTheCommit: [LookBeforeTheParts] = [
    .description, .workflow, .standard, .keysAndPrivateNames, .planReviews, .trailers,
    .containerFile,
  ]
  let looks = LookBeforeTheParts.allCases.map {
    (WhereAGateStopped.look($0), ofTheCommit.contains($0))
  }
  let atTheEnd = StopAfterTheParts.allCases.map { (WhereAGateStopped.afterItsLastPart($0), true) }
  let ofAnothersCrash = WhereAGateStopped.parts(["failed at p/a"], isOfAnothersCrash: true)
  for (stopped, isTheCommits) in looks + atTheEnd + [
    (step, true), (.nowhereItNames, false), (ofAnothersCrash, false),
  ] {
    for tries in [[stopped, stopped], [stopped, step], [step, stopped]] {
      let run = try ran([.exited(1), .exited(1)], stopped: tries).run
      #expect(isOfTheCommit(run.failures) == isTheCommits, "\(tries)")
    }
  }
}

/// The commit is run again, and is not said to need no mend where a try failed for itself.
@Test func anUndecidedRunThatFailedForItselfAtOneTryIsNotToldToNeedNoMend() throws {
  let step = WhereAGateStopped.parts(["failed at p/a"])
  let crash = WhereAGateStopped.parts(["failed at p/a"], isOfAnothersCrash: true)
  for (tries, mayBeTheCommits) in [
    ([crash, step], true), ([step, crash], true), ([crash, crash], false),
    ([crash, .nowhereItNames], false),
  ] {
    let run = try ran([.exited(1), .exited(1)], stopped: tries).run
    #expect(!isOfTheCommit(run.failures), "\(tries)")
    let said = saidInPlaceOfAMend(ofUndecided: run.failures)
    #expect(said.contains("mend nothing of it") == !mayBeTheCommits, "\(said)")
    #expect(said.contains("which may be the commit's") == mayBeTheCommits, "\(said)")
  }
}

/// What a step did in the first try is told as that, by the second try's pass and by one it found alike: docker, the network
/// and the load have no part in it.
@Test func whatAStepDidInTheFirstTryIsToldAndNotLeftToChance() throws {
  for why in StopAfterTheParts.allCases {
    let mend =
      switch why {
      case .filesChanged: "A step writes files of the checkout, which what the first run printed, "
      case .shippedFilesChanged:
        "A part wrote or deleted a file that a step before it ships, which what the first run printed, "
      case .folderLeft:
        "A step left a folder that cannot be removed, which what the first run printed, "
      }
    for (second, how) in [
      (WhereAGateStopped.onceItsPassWasRecorded, "and every step passed when it ran once more."),
      (.atARecordedPass, "and nothing ran once more, as another run passed every step."),
    ] {
      let run = try ran(
        [.exited(1), .exited(0)], stopped: [.afterItsLastPart(why), second]
      ).run
      // but for the paths of its logs, whose folder may have any name
      let told = run.logs.reduce(
        message(of: run, named: "A run", inPlaceOfAMend: nil, also: "", commits: "")
      ) { $0.replacing($1, with: "") }
      #expect(
        told.contains("A run did not pass: \(why.said), \(how)\n\(mend)above, names, "), "\(told)")
      #expect(!told.contains("chance"), "\(told)")
      #expect(!told.contains("docker"), "\(told)")
    }
  }
}
