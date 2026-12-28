import Foundation

/// How a whole gate ended that nobody watched, its failed steps run once more: that of `one-gate test --all --note
/// --unattended`.
enum RunEnd: Equatable {
  case passed
  /// Each step that failed ran once more, and passed.
  case passedAtTheSecondRun(failed: String)
  /// None ran once more, as a pass of every step for the same files was recorded once the run had begun: by another run on
  /// the machine, or by its own first try, which failed after that (`Failure.whosePass`).
  case foundAPass(failed: String)
  case failed(at: String)
}

/// For a gate that hangs: each program it starts has a bound of its own, and its wait for an agent's run counts too.
private let longestRun = programTimeBound * 3
private let logsKept: TimeInterval = 14 * 24 * 3600

/// One run of a gate, a program of its own, that came to its end.
struct GateRun {
  let end: End
  /// The file that holds all it printed.
  let log: String
  /// By the gate's own word.
  let stopped: WhereAGateStopped

  /// The status of a run that ended by itself; nil where a signal or its bound ended it, or a program of its that was
  /// ended by a signal.
  var ownStatus: Int32? {
    guard case .exited(let status) = end, status <= 128 else { return nil }
    return status
  }

  /// What its steps did after which the gate, though each of them passed, gave no pass; nil where it stopped elsewhere or
  /// did not end by itself.
  var didAtTheEnd: StopAfterTheParts? {
    guard ownStatus != nil, case .afterItsLastPart(let why) = stopped else { return nil }
    return why
  }
}

/// Runs `words`, a gate's, in `folder`, all it prints in a new file of the folder `logs`; `name` is the repository's.
/// Ended, the gate has `graceOfAGate`, after which it is killed: a cleanup that is not over by then is cut off.
/// `began` is told that file once the gate has started, as where a signal comes there is no run to answer. `bound` is
/// `longestRun` but in a test, which gives a shorter one, and `now`, by which that file is named, the time but in a test,
/// which gives two runs one second.
///
/// The gate is given a file beside that one to say in where it stopped, which is read here, so that no caller starts one
/// without it. The file stays as long as the output does: a folder of this call's own could not be removed where the
/// process has no file left to open, and the run would be lost with that error.
func runOfAGate(
  _ words: [String], of name: String, in folder: String, environment: [String: String] = [:],
  logs: String, now: Date = Date(), stoppingAfter bound: Duration = longestRun,
  began isTold: (_ log: String) -> Void = { _ in }, say: (Line) -> Void
) throws -> GateRun {
  let at = now.formatted(.iso8601.timeSeparator(.omitted))
  let path = try makeLog(
    named: "\(logs)/\(name)-\(at)-\(words.contains("--all") ? "all" : "again")")
  say(.passed("\(name): \(words.joined(separator: " ")) began, its output in \(path)"))
  let began = ContinuousClock.now
  let whereItStopped = "\(path).stopped"
  let running = try Running(
    gate: words, in: folder,
    environment: .ofThisProcess(
      adding: environment.merging([whereItStoppedVariable: whereItStopped]) { $1 }),
    output: .file(path), errors: .file(path), endingWithin: graceOfAGate)
  isTold(path)
  let end = try running.wait(stoppingAfter: bound)
  // at a signal to this program the gate was asked to end, so its end says nothing of the commit
  try refuseIfInterrupted()
  say(.passed("\(name): it ended after \(seconds(since: began))s with \(end.whatHappened)"))
  return GateRun(end: end, log: path, stopped: try WhereAGateStopped.read(from: whereItStopped))
}

/// Makes the empty file that a gate's output goes to, and answers its path: `<stem>.txt`, or where that stands
/// `<stem>-2.txt` and so on.
///
/// It is made here and not by the start of the gate, some moments later: another run of a repository of the same name that
/// begins in the same second would find no file yet and take the same name, and the output of both, and where each
/// stopped, would be one run's.
private func makeLog(named stem: String) throws -> String {
  var path = "\(stem).txt"
  var count = 1
  while true {
    do {
      try makeFile(path, holding: Data())
      return path
    } catch let error as POSIXError where error.code == .EEXIST {
      count += 1
      path = "\(stem)-\(count).txt"
    } catch {
      throw Refused(
        "\(path), the file for what the gate prints, cannot be made, so that gate was not started: "
          + "\(systemsWords(of: error)): mend that and run the command again")
    }
  }
}

func removeOldLogs(
  in folder: String, now: Date,
  modified: (_ log: String) throws -> Date? = modificationDate(of:)
) throws {
  for name in try names(inFolder: folder) {
    let path = "\(folder)/\(name)"
    if let made = try modified(path), now.timeIntervalSince(made) > logsKept {
      try FileManager.default.removeItem(atPath: path)
    }
  }
}

func modificationDate(of file: String) throws -> Date? {
  try FileManager.default.attributesOfItem(atPath: file)[.modificationDate] as? Date
}

/// A whole gate that came to its end, with the second run a failure has.
struct WholeRun {
  let end: RunEnd
  /// It passed, and origin has no note of it.
  let isNotNoted: Bool
  /// Of each run that failed.
  let failures: [Failure]
  let logs: [String]
}

/// Runs a whole gate by `run`, which is given the words and the variables the gate is started with beside them, and after
/// a failure the failed steps once more. The variables tell the second try that it is one (`SecondTry`), which records no
/// pass. `oneGate` is the program's file, and `recordBefore` what the record held before the run.
func wholeRun(
  by oneGate: String, recordBefore: RecordBefore,
  _ run: (_ words: [String], _ variables: [String: String]) throws -> GateRun
) throws -> WholeRun {
  let first = try run([oneGate, "test", "--all", "--note"], [:])
  let isNotNoted = first.end == .exited(doneWithNoNote)
  if first.end == .exited(0) || isNotNoted {
    return WholeRun(end: .passed, isNotNoted: isNotNoted, failures: [], logs: [first.log])
  }
  // ended at its bound, it is not given as long again
  if case .stoppedByThisProcess(let stop) = first.end {
    let bound = nameOfTheBound(of: stop.after)
    let failure = Failure(
      key: bound, told: bound, isSaidByItsOutput: false, run: first)
    return WholeRun(
      end: .failed(at: bound), isNotNoted: false, failures: [failure], logs: [first.log])
  }
  let failed = failure(of: first)
  // the steps that failed, where the first try ran: on Linux in a container of their own. A run that named no step is run
  // again too: a file that is not there and a docker that does not answer end it with the same exit status, and docker may
  // answer by then. Never with --note: a pass at the second run is left to chance, and GitHub is not to take it as a pass
  let secondTry = SecondTry(
    steps: first.ownStatus == nil ? nil : first.stopped.stepsToRunAgain,
    checks: first.stopped.checksThatEndedIt,
    // one that ran nothing for a pass found no fault in what that pass says
    notCounted: first.stopped == .atARecordedPass ? nil : recordBefore, isInANewContainer: false)
  let second = try run(
    [oneGate] + secondTry.words, [secondTryVariable: try secondTry.value()])
  let logs = [first.log, second.log]
  if second.end == .exited(0) {
    // it ends with 0 only once each step it was told to run did run, or at a pass
    return WholeRun(
      end: second.stopped == .atARecordedPass
        ? .foundAPass(failed: failed.key) : .passedAtTheSecondRun(failed: failed.key),
      isNotNoted: false, failures: [failed], logs: logs)
  }
  let failedAgain = failure(of: second)
  return WholeRun(
    end: .failed(at: failedAgain.key), isNotNoted: false, failures: [failed, failedAgain],
    logs: logs)
}

/// By this a run is said to have failed that its bound ended: the same each time, where the end's own words hold the numbers of
/// processes.
private func nameOfTheBound(of bound: Duration?) -> String {
  "its bound of \((bound ?? longestRun).inSeconds), where it was ended"
}

/// What the gate's last lines say of its end, read by `saidIn` in the file of all it printed; where a signal or the machine
/// ended it, what it printed last holds a time or a size, and the end alone is the same each time. One that its bound ended
/// is told by the end's words, which are another each time (`nameOfTheBound`).
func whatFailed(_ run: GateRun, saidIn: (_ log: String) -> String) -> String {
  run.ownStatus == nil
    ? "\(noStepNamed), as it ended with \(run.end.whatHappened)" : saidIn(run.log)
}

/// A run's failure, as it is kept and as its message tells it.
struct Failure {
  /// What `RunEnd` keeps of it.
  let key: String
  let told: String
  /// The gate ended by itself and named no step, so what it printed last says why.
  let isSaidByItsOutput: Bool
  let run: GateRun

  var stopped: WhereAGateStopped { run.stopped }

  /// What is said of the pass that the second try found after it.
  var whosePass: String {
    stopped.isAtAPass
      ? "every step had passed before that, by the pass recorded"
      : "another run passed every step"
  }
}

private func failure(of run: GateRun) -> Failure {
  if let why = run.didAtTheEnd {
    return Failure(key: why.said, told: why.said, isSaidByItsOutput: true, run: run)
  }
  if case .stoppedByThisProcess(let stop) = run.end {
    return Failure(
      key: nameOfTheBound(of: stop.after), told: whatFailed(run) { _ in noStepNamed },
      isSaidByItsOutput: false, run: run)
  }
  var isSaidByItsOutput = false
  let key = whatFailed(run) { log in
    isSaidByItsOutput = run.stopped.steps == nil
    let key = failureKey(of: run.stopped.steps, inEndOf: log)
    // another failure than the same step's own, which is told though this one was
    return run.stopped.isOfAnothersCrash
      ? "\(key), for the crash of another repository's test program" : key
  }
  return Failure(
    key: key, told: isSaidByItsOutput ? noStepNamed : key, isSaidByItsOutput: isSaidByItsOutput,
    run: run)
}

/// What a run is said to have failed at where neither it nor its last lines name a step or say what kept its pass from it
/// after the last: refused before any, or ended by an error of its own.
let noStepNamed = "no step it names"

/// The line that names the files of all that the runs of a gate printed: a program that starts gates finds them by the
/// last line that begins so, as what a step printed, which may stand before it, may hold one too.
func lineOfTheFiles(_ logs: [String]) -> String {
  "All it printed: \(logs.joined(separator: " and "))"
}

/// What a reader needs who has the last lines alone of a run that did not pass, so what is wanted stands after what each
/// try printed, and the list of commits, which is long after many days with no pass, before that; empty for one that did. `named` is the run, as `one-gate test --all --note --unattended of app at
/// 0123456789ab on Linux`, `inPlaceOfAMend` what is wanted of a failure that is not surely the commit's (`isOfTheCommit`),
/// nil where a mend is, `also` what else is to be known, a line or more, and `commits` those since the last pass
/// (`commitsSaid`).
func message(
  of run: WholeRun, named name: String, inPlaceOfAMend: String?, also: String, commits: String
) -> String {
  let failed = run.failures.map(\.told).joined(separator: "; run once more, it ended so: ")
  let namesNoStep = run.failures.last?.isSaidByItsOutput == true
  let noNoteOfAPass =
    "The commit has no note of a pass, which a release of it needs: a run that passes at once gives it one, as one-gate "
    + "test --all --note does."
  let chance =
    namesNoStep
    ? "So what it printed last, above, is left to chance: docker, the network or the machine's load may be its "
      + "cause: find which."
    : "So a step's end is left to chance, the machine's load or another run beside it: find which from the "
      + "output, and mend the test or what it waits for."
  // what a step did in the first run is no chance, whether the steps passed since or a pass was found
  let didAtTheEnd = run.failures.first?.run.didAtTheEnd
  let ofTheFirstRun = didAtTheEnd.map(whatAStepDid) ?? inPlaceOfAMend ?? chance
  let what: String
  let wanted: String
  switch run.end {
  case .passed: return ""
  case .passedAtTheSecondRun:
    what =
      didAtTheEnd == nil
      ? "\(failed), and the same files passed when \(namesNoStep ? "every step" : "those steps") ran once more"
      : "\(failed), and every step passed when it ran once more"
    wanted = "\(ofTheFirstRun) \(noNoteOfAPass)"
  case .foundAPass:
    let whose = run.failures[0].whosePass
    what = "\(failed), and nothing ran once more, as \(whose)"
    wanted =
      "\(ofTheFirstRun) This run gives the commit no note of a pass, which a release of it needs: where "
      + "it has none by now, one-gate test --all --note in this clone notes the pass recorded"
  case .failed:
    what = failed
    let mend =
      "Mend it before new work: "
      + (namesNoStep
        ? "what it printed last, above, says what to mend, and one-gate test may pass all the same, as one-gate test --all "
          + "alone asks for some of it. "
        : run.failures.last?.stopped.needsARunOfAll == true
          ? "one-gate test --all alone is sure to show it again, as a step failed for a file it ships or left a folder that "
            + "cannot be removed, which its lines name. "
          : "one-gate test runs those steps until they pass. \(whereATryRunsOnLinux)")
      + "Once the mend is on main, one-gate due names its new tip. A mend that makes no commit, of a file "
      + "git ignores or of the machine, is not seen by it: one-gate test --all --note shows whether main passes then."
    wanted = inPlaceOfAMend ?? mend
  }
  return
    ([commits] + printedLast(run.failures)
    + ["\(name) did not pass: \(what).", wanted, also, lineOfTheFiles(run.logs)])
    .joined(separator: "\n")
}

/// What a mend of a step goes by on Linux, where a run by hand of the steps that failed is not made as the tries were; ""
/// on macOS, where it is.
private let whereATryRunsOnLinux =
  GateSystem.current == .linux
  ? "It runs them on the machine itself, and each try of a whole gate runs in a container of \(containerFile): where they "
    + "pass by it, they need what the machine has and that file does not install, which one-gate test --all alone shows "
    + "again. " : ""

/// What is to be mended of a run whose steps each passed and did `why`, the lines of whose first try name the file or the
/// folder.
private func whatAStepDid(_ why: StopAfterTheParts) -> String {
  let output = "what the first run printed, above,"
  return switch why {
  case .filesChanged:
    "A step writes files of the checkout, which \(output) names, and a run in which it does is given no pass: it is to "
      + "write them elsewhere, as in the folder {folder} of its command, or git is to ignore them."
  case .shippedFilesChanged:
    "A part wrote or deleted a file that a step before it ships, which \(output) names, and a run in which it does is "
      + "given no pass: it is to leave that file as it is and write elsewhere, as in the folder {folder} of its command."
  case .folderLeft:
    "A step left a folder that cannot be removed, which \(output) names, and a run in which it does is given no pass: it "
      + "is to end what it started there and give back each right to a folder it took away, before it ends."
  }
}

/// How many commits a message names, the newest.
private let commitsNamed = 30

/// The commits of `clone` from the one that passed last to `tip`, which are those a failure may come from; `none` is
/// said where no such pass is known.
func commitsSaid(since passed: String?, to tip: String, in clone: String, none: String)
  -> String
{
  guard let passed else { return none }
  let commits = "\(passed)..\(tip)"
  let list: String
  do {
    // one more than are named tells that there are older ones
    var lines = try answer(
      git(["log", "--format=%h %s", "-n", "\(commitsNamed + 1)", commits]), in: clone
    ).split(separator: "\n")
    if lines.count > commitsNamed {
      lines[commitsNamed] =
        "(older ones are left out, as \(commitsNamed) are named at the most: git log --oneline \(commits) in \(clone) lists them all)"
    }
    list = lines.joined(separator: "\n")
  } catch {
    // nothing is thrown, as the failure that is told would be lost with it. A commit main left behind may be gone from the
    // clone
    list =
      interruptingSignal != nil
      ? "a signal ended one-gate before git had listed them: git log --oneline \(commits) in \(clone) lists them"
      : "git cannot list them: \(error)"
  }
  return "Commits since the last full pass, \(passed.prefix(12)), the newest first:\n\(list)"
}
