import Foundation

// Each name of the library's that a target importing OneGate uses, and none of those that both declare (run, attempt,
// attemptInOneLog, answer, Running, Waited, programOnPath): of these a call finds this module's alone, which refuse what no gate may
// start, and never the library's, which would start it.
@_exported public import enum ProcessRunner.AtASignal
@_exported public import enum ProcessRunner.End
@_exported public import struct ProcessRunner.EndedProgram
@_exported public import struct ProcessRunner.MayStillRun
@_exported public import enum ProcessRunner.OutputDestination
@_exported public import enum ProcessRunner.ProgramEnvironment
@_exported public import struct ProcessRunner.Refused
public import struct ProcessRunner.Running
@_exported public import struct ProcessRunner.SignalReport
@_exported public import struct ProcessRunner.Stop
// what this file's own stand before, called by the library's name in front of theirs
public import func ProcessRunner.attemptInBytes
public import func ProcessRunner.attemptInOneLog
@_exported public import func ProcessRunner.handleSignals
@_exported public import var ProcessRunner.interruptingSignal
public import func ProcessRunner.programOnPath
public import let ProcessRunner.programOutputBound
@_exported public import let ProcessRunner.programTimeBound
@_exported public import func ProcessRunner.refuseIfInterrupted
@_exported public import func ProcessRunner.setSignalReport

/// What a question to a program answers, and nil where the program refuses it, which is an end of its own with another
/// status than 0. It throws where the program gave no answer: it did not start, ran past its bound or was ended by a
/// signal, the gate's own too. `refused` is told of a refusal first, for a caller to which it is an error.
package func answerWhereItPasses(
  _ words: [String], in folder: String, environment: ProgramEnvironment = .ofThisProcess(),
  refused told: (Refused) throws -> Void = { _ in }
) throws -> String? {
  do {
    return try answer(words, in: folder, environment: environment)
  } catch let refused as Refused {
    try refuseIfInterrupted()
    guard refused.isOfTheProgramItself else { throw refused }
    try told(refused)
    return nil
  }
}

extension Refused {
  /// Whether it is the program's own no: it ended by itself, for which the call is refused, with another status than 0. Of a
  /// start that is refused though its program ran, the end may be exit status 0: that program refused nothing, and what
  /// it answered is lost.
  package var isOfTheProgramItself: Bool {
    if case .exited(let status)? = end { status != 0 } else { false }
  }
}

/// How the program had ended whose answer `error` keeps from its caller, whether that end is why or not, as where the program printed more
/// than is read. Nil where it is not known, as after a signal.
func howTheProgramEnded(whichGaveNoAnswerFor error: any Error) -> End? {
  if let tooMuch = error as? WroteTooMuch { return tooMuch.end }
  guard let refused = error as? Refused else { return nil }
  return refused.end ?? refused.endThatIsNotTheCause
}

/// Why OneGate starts no such words, or nil.
package func startRefusal(_ words: [String], environment: [String: String]) -> String? {
  gradleRefusal(words) ?? xcodebuildRefusal(words, environment: environment)
    ?? javaRefusal(words, environment: environment) ?? simulatorRefusal(words)
}

extension ProgramEnvironment {
  /// The variables the call itself gives.
  fileprivate var given: [String: String] {
    switch self {
    case .ofThisProcess(let added, _): added
    case .only(let these): these
    }
  }

  fileprivate func adding(_ variables: [String: String]) -> ProgramEnvironment {
    switch self {
    case .ofThisProcess(let added, let leftOut):
      .ofThisProcess(adding: added.merging(variables) { $1 }, leavingOut: leftOut)
    case .only(let these): .only(these.merging(variables) { $1 })
    }
  }

  fileprivate func without(_ names: [String]) -> ProgramEnvironment {
    switch self {
    case .ofThisProcess(let added, let leftOut):
      .ofThisProcess(adding: added, leavingOut: leftOut + names)
    case .only(let these): .only(these.filter { !names.contains($0.key) })
    }
  }
}

/// What a gate is told by the program that started it, of that one run alone: the files it says its place and where it
/// stopped in, which a gate among its programs would write over, that it is a second try, which such a gate is not, and that
/// the checkout is held for it, which it is for no such gate.
let variablesOfOneGate = [
  placeVariable, whereItStoppedVariable, secondTryVariable, holdsTheCheckoutVariable,
]

/// Names the file a gate writes where it stopped in (`WhereAGateStopped`). A gate in a container is given one for the gate
/// outside, and no program of a step has it.
package let whereItStoppedVariable = "ONE_GATE_STOPPED"

/// Tells a gate that it is a second try, in JSON (`SecondTry`). No program of a step has it.
package let secondTryVariable = "ONE_GATE_SECOND_TRY"

/// What a program on macOS is started without, as the system answers with the run's folder by this variable, and with the
/// user's own where it is not there. One that is `given` a TMPDIR, as a step names one, would pass over that. Gradle's
/// daemon outlives the run: Java asks the system once, as the daemon begins, so each later build in it would have the
/// folder of a run that has ended.
private func variablesOfTheRunsFolder(notFor words: [String], given: [String: String]) -> [String] {
  guard given[variableOfTheSystemsFolders] == nil else { return [] }
  return given["TMPDIR"] != nil || startsGradle(words) ? [variableOfTheSystemsFolders] : []
}

/// Has the library run a program of a gate's by `start`: refuses before what would run by the project's own settings, and writes
/// the files of the standard its words name. `isOwn` is of OneGate's own programs, which may be what it refuses of another:
/// its simctl. `start` is given the variables without `gitVariablesThatChangeItsAnswers`, but for one that `environment`
/// gives, and with `variablesOfEachGit` where it is a git of OneGate's; and without those of `variablesOfOneGate`; with `keepsItsFiles` those that `environment` gives are the program's
/// own, and stay. `begun` is called once the program runs, also where its start is refused then
/// (`Refused.isOfAStartWhoseProgramRan`): it is for a `start` that does no more than that.
private func ofAGate<Made: ~Copyable>(
  _ words: [String], environment: ProgramEnvironment = .ofThisProcess(), isOwn: Bool = false,
  keepsItsFiles: Bool = false, begun: () -> Void = {},
  by start: (_ environment: ProgramEnvironment) throws -> Made
) throws -> Made {
  let environment = environment.adding(isAGitOfOneGates(words) ? variablesOfEachGit : [:])
  let given = environment.given
  if !isOwn, let why = startRefusal(words, environment: given) { throw Refused(why) }
  try writeStandardFiles(namedIn: words)
  reportSignalsByTheGate()
  do {
    // one that is both added and left out would be left out
    let made = try start(
      environment.without(
        variablesOfOneGate.filter { !keepsItsFiles || given[$0] == nil }
          + gitVariablesThatChangeItsAnswers.filter { given[$0] == nil }
          + variablesOfTheRunsFolder(notFor: words, given: given)))
    begun()
    return made
  } catch let refused as Refused {
    if refused.isOfAStartWhoseProgramRan { begun() }
    throw refusedInTheContainer(refused, beginning: "cannot start \(named(words)): ")
  }
}

/// `refused`, which says what to install where the gate is in its container and no folder of the PATH holds the program. One
/// that is there and may not be run has no `notOnThePath`, and is told as the library does, with the mend of its rights.
private func refusedInTheContainer(_ refused: Refused, beginning: String = "") -> Refused {
  guard isInTheContainer, let missing = refused.notOnThePath else { return refused }
  return refused.replacingDescription(
    with:
      "\(beginning)no folder of the PATH holds \(missing.program) (\(missing.path)): every step of one-gate test --all runs in "
      + "a container, which has what \(containerFile) puts there: \(debianPackageToAdd(for: missing.program))"
  )
}

package enum Waited: ~Copyable, Sendable {
  case ended(End)
  case running(Running)
}

/// `ProcessRunner`'s, for a program that `ofAGate` lets start.
package struct Running: ~Copyable, Sendable {
  private var program: ProcessRunner.Running

  static var timeToEnd: Duration { ProcessRunner.Running.timeToEnd }

  /// The longest that ending a program takes, asked to end `grace` before it is killed.
  static func mostTimeToEnd(endingWithin grace: Duration) throws -> Duration {
    try ProcessRunner.Running.mostTimeToEnd(endingWithin: grace)
  }

  private init(_ program: consuming ProcessRunner.Running) { self.program = program }

  /// `begun` is called once the program runs, also where this throws all the same, as the system refused the start by then: for a
  /// caller to which a program that did not run is another thing than one that may have done its work.
  package init(
    _ words: [String], in folder: String? = nil, environment: ProgramEnvironment = .ofThisProcess(),
    input: String = "/dev/null", output: OutputDestination, errors: OutputDestination,
    endingWithin grace: Duration = ProcessRunner.Running.timeToEnd,
    atASignal: AtASignal = .endsAsWork, begun: () -> Void = {}
  ) throws {
    program = try ofAGate(words, environment: environment, begun: begun) {
      try ProcessRunner.Running(
        words, in: folder, environment: $0, input: input, output: output, errors: errors,
        endingWithin: grace, atASignal: atASignal)
    }
  }

  /// For a program that is a gate itself, which needs longer than its own programs to end: once asked to end it has
  /// `grace`. It is given those of `variablesOfOneGate` that `environment` names, which are its own.
  package init(
    gate words: [String], in folder: String, environment: ProgramEnvironment,
    output: OutputDestination, errors: OutputDestination, endingWithin grace: Duration
  ) throws {
    program = try ofAGate(words, environment: environment, isOwn: true, keepsItsFiles: true) {
      try ProcessRunner.Running(
        words, in: folder, environment: $0, output: output, errors: errors, endingWithin: grace)
    }
  }

  /// Starts what `startRefusal` would refuse of a gate too: OneGate's own simctl, and the gate itself under strace. `begun` is as at the
  /// other.
  package init(
    starting words: [String], in folder: String? = nil, output: OutputDestination,
    errors: OutputDestination, endingWithin grace: Duration = ProcessRunner.Running.timeToEnd,
    atASignal: AtASignal = .endsAsWork, begun: () -> Void = {}
  ) throws {
    program = try ofAGate(words, isOwn: true, begun: begun) {
      try ProcessRunner.Running(
        words, in: folder, environment: $0, output: output, errors: errors, endingWithin: grace,
        atASignal: atASignal)
    }
  }

  package consuming func wait(stoppingAfter bound: Duration = programTimeBound) throws -> End {
    try program.wait(stoppingAfter: bound)
  }

  /// As `wait(stoppingAfter:)`, and what it left running in its group is ended too where it ended by itself, before its end is
  /// given: a process that went out of its group by then runs on. Throws, with that end, where what it left may still run.
  consuming func waitThenEndWhatItLeft(stoppingAfter bound: Duration) throws -> End {
    let limit = ContinuousClock.now + bound
    // short at first, as the library's own wait, which gives up what a program left
    var pause: useconds_t = 1_000
    while try program.howItEnded() == nil, ContinuousClock.now <= limit {
      usleep(pause)
      pause = min(pause * 2, 20_000)
    }
    let end = try program.end()
    if case .stoppedByThisProcess(let stop) = end { return stop.past(bound) }
    return end
  }

  package consuming func wait(upTo time: Duration) throws -> Waited {
    switch try program.wait(upTo: time) {
    case .ended(let end): .ended(end)
    case .running(let still): .running(Running(still))
    }
  }

  /// As `wait(stoppingAfter:)`, in turns, and no longer than a program of the cleanup's may run once a signal came to this
  /// process, also where it ran by then (`timeForACleanup`); for one of the work's a signal ends the wait as ever. Before each
  /// turn `eachTurn` is told how long it has run.
  consuming func waitInTurns(
    stoppingAfter bound: Duration, within grace: Duration = graceOfAGate,
    eachTurn: (_ ran: Duration) -> Void = { _ in }
  ) throws -> End {
    let began = ContinuousClock.now
    var program = self
    while true {
      let ran = began.duration(to: .now)
      eachTurn(ran)
      guard ran < bound else { return try program.stop().past(bound) }
      guard
        let left = try timeForACleanup(bound - ran, since: timeSinceTheSignal(), within: grace)
      else {
        return try program.stop().past(.seconds((ran / .seconds(1)).rounded(.up)))
      }
      switch try program.wait(upTo: min(left, .milliseconds(200))) {
      case .ended(let end): return end
      case .running(let still): program = still
      }
    }
  }

  borrowing func processes() throws -> [Int32] { try program.processes() }

  /// Whether it has ended, which leaves its end to the wait. It is told after a signal to this process too, for a caller that
  /// reads what the program prints until then: `howItEnded()` of the library throws from the signal on.
  borrowing func hasEnded() -> Bool {
    var its = unsafe siginfo_t()
    let isAsked =
      unsafe waitid(P_PID, id_t(program.pid), &its, WEXITED | WNOHANG | WNOWAIT) == 0
    // where its end was taken by another way, the wait says so
    return unsafe isAsked ? its.si_signo != 0 : errno == ECHILD
  }

  mutating func askToEnd() { program.askToEnd() }

  /// Ends it and all it started, for its caller: one that had ended by itself by then is told as stopped too, with what of it
  /// may still run, for which the library throws in the place of its end.
  package consuming func stop() throws -> Stop {
    let ended: Result<End, any Error>
    do { ended = .success(try program.end()) } catch { ended = .failure(error) }
    return try Self.stop(ended)
  }

  /// As `stop()`, what it started first: each process that `isEndedFirst` answers true of, with all that one started.
  consuming func stopAfterWhatItStarted(where isEndedFirst: (Int32) -> Bool) throws -> Stop {
    let ended: Result<End, any Error>
    do {
      ended = .success(try program.endWhatItStartedThenItself(where: isEndedFirst))
    } catch { ended = .failure(error) }
    return try Self.stop(ended)
  }

  /// As `stop()`, with its own group killed at once and asked nothing.
  package consuming func stopByAKill() throws -> Stop {
    let ended: Result<End, any Error>
    do { ended = .success(try program.killThenEndWhatItStarted()) } catch {
      ended = .failure(error)
    }
    return try Self.stop(ended)
  }

  private static func stop(_ ended: Result<End, any Error>) throws -> Stop {
    do {
      if case .stoppedByThisProcess(let stop) = try ended.get() { return stop }
      return Stop(after: nil, isKilled: false)
    } catch let refused as Refused where refused.end != nil && refused.mayStillRun != nil {
      return Stop(after: nil, isKilled: false, mayStillRun: refused.mayStillRun)
    }
  }
}

extension Stop {
  /// The end of a program that its caller stopped as it ran past `bound`, by the caller's own count.
  package func past(_ bound: Duration) -> End {
    var stop = self
    stop.after = bound
    return .stoppedByThisProcess(stop)
  }
}

extension Duration {
  /// "60 s", "0.5 s".
  package var inSeconds: String {
    let seconds = self / .seconds(1)
    return seconds == seconds.rounded() ? "\(Int(seconds)) s" : "\(seconds) s"
  }
}

/// What a program that is a gate itself, asked to end, is given before it is killed, its cleanup undone: it ends its own
/// program, then what that started in groups of its own, each asked and killed after `timeToEnd` (`mostTimeToEnd` of
/// ProcessRunner's `Running` says how long that takes at the most), and deletes what it made.
package let timeAGateHasToEnd = ProcessRunner.Running.timeToEnd * 5

/// Within which a gate has ended once a signal came to it: who starts one gives it as long before it is killed, as
/// `--unattended` does. The end of one that overruns it takes that run `mostTimeToEnd(endingWithin: graceOfAGate)` at the most,
/// which README.md tells whoever writes a service that stops an `--unattended`. What it waits for by then is bounded: its work's
/// programs by the time that each has to end, and those of its cleanup by what these leave (`timeForACleanup`). What a gate had no
/// time for, or was killed over, is left: the next run in a container deletes the container, the image and the folder of
/// a run whose process is gone (`removeWhatEndedRunsLeft`), the next on a simulator deletes the simulators of one
/// (`deleteAbandoned`, `deleteHalfMade`), and the next of any subcommand that makes a temporary folder its own
/// (`inAFolderOfItsOwn`). A ref that a note was built in (`pushNote`) stays, as no run looks for it.
package let graceOfAGate: Duration = .seconds(120)

/// What a program of the cleanup, ended as it ran past its bound, is given before it is killed: it hangs, and has nothing
/// of its own to clean up.
let timeACleanupHasToEnd: Duration = .seconds(1)

/// Of `graceOfAGate`, what is kept for all that is no program: folders that are removed, and the last lines.
let keptForTheLastLines: Duration = .seconds(5)

/// How long a program of the cleanup may run from now on, given `bound` by its caller: no longer than until it can be
/// ended within `grace` of the first signal, which came `since` ago, by the longest that its end may take. Nil where
/// nothing is left of that, so that it is not started, or is ended.
func timeForACleanup(
  _ bound: Duration, since: Duration?, within grace: Duration = graceOfAGate
) throws -> Duration? {
  guard let since else { return bound }
  let left =
    try grace - keptForTheLastLines - since
    - Running.mostTimeToEnd(endingWithin: timeACleanupHasToEnd)
  return left > .zero ? min(bound, left) : nil
}

/// The Debian package that holds a program whose package has another name, as trixie names them: OneGate's own
/// (node for basedpyright, java for detekt, pgrep for `one-gate running`) (MachineTests'
/// `anImageWithThePackagesTheRefusalsNameHoldsTheirPrograms` installs each and starts the program).
let debianPackages = ["java": "default-jre-headless", "node": "nodejs", "pgrep": "procps"]

/// What one-gate.Dockerfile is told to add for a program its container lacks: the package by its own name where it is
/// known, else how to find it, as a package of another name than its program's is not guessed.
func debianPackageToAdd(for program: String) -> String {
  if let package = debianPackages[program] {
    return "add the Debian package \(package), which holds \(program), to its apt-get install"
  }
  return
    "add the Debian package that holds \(program) to its apt-get install (where its name is another, apt-file "
    + "search --regexp 'bin/\(program)$' names it)"
}

/// The file a program of that name is started from. In the full run's container the refusal says what to install there.
package func programOnPath(
  _ program: String, environment: ProgramEnvironment = .ofThisProcess()
) throws -> String {
  do {
    return try ProcessRunner.programOnPath(program, environment: environment)
  } catch {
    throw refusedInTheContainer(error)
  }
}

package func named(_ words: [String]) -> String { ProcessRunner.Running.firstWords(of: words) }

package func run(
  _ words: [String], in folder: String? = nil, environment: ProgramEnvironment = .ofThisProcess(),
  output: OutputDestination, errors: OutputDestination,
  stoppingAfter bound: Duration = programTimeBound
) throws {
  let end = try Running(
    words, in: folder, environment: environment, output: output, errors: errors
  ).wait(stoppingAfter: bound)
  guard end == .exited(0) else {
    throw Refused("\(named(words)) ended with \(end.whatHappened)", end: end)
  }
}

/// `files`, words of a command that stand after `words`, in portions that one command each takes. The system starts none
/// whose words and environment, each with the pointer to it, are longer than its bound (2 MB on Linux, which a smaller
/// stack makes less, and 1 MB on macOS), and says so with no fix. Half of it is given to the words, and the other left to
/// the environment and to what a program such as a toolchain's manager puts before them as it starts another.
package func portions(of files: [String], after words: [String]) -> [[String]] {
  // of a stack with no bound the C library makes a number that the system does not hold to
  let bound = min(sysconf(Int32(_SC_ARG_MAX)), 2 << 20) / 2
  func length(_ word: String) -> Int { word.utf8.count + 1 + MemoryLayout<Int>.size }
  let before = words.reduce(0) { $0 + length($1) }
  var portions: [[String]] = []
  var room = 0
  for file in files {
    room -= length(file)
    if room < 0 {
      portions.append([])
      room = bound - before - length(file)
    }
    portions[portions.count - 1].append(file)
  }
  return portions
}

/// What the program printed, its errors apart: refused, they come before how it ended (its output when it wrote no
/// error); passed, they are dropped.
package func answer(
  _ words: [String], in folder: String? = nil, environment: ProgramEnvironment = .ofThisProcess(),
  stoppingAfter bound: Duration = programTimeBound
) throws -> String {
  try answer(
    words, in: folder, environment: environment, stoppingAfter: bound, atASignal: .endsAsWork)
}

/// The same of a program that may be the cleanup's, which no first signal ends: so its bound is given with the mark.
func answer(
  _ words: [String], in folder: String? = nil, environment: ProgramEnvironment = .ofThisProcess(),
  stoppingAfter bound: Duration, atASignal: AtASignal
) throws -> String {
  let (end, output, errors) =
    atASignal == .runsAsCleanup
    ? try attemptInTheCleanup(
      words, in: folder, environment: environment, stoppingAfter: bound, within: graceOfAGate)
    : try attempt(words, in: folder, environment: environment, stoppingAfter: bound)
  guard end == .exited(0) else { throw refusal(of: words, end, saying: errors, output) }
  return output
}

/// Why a program gave no answer. One that writes its errors to its output is read there.
func refusal(
  of words: [String], _ end: End, saying errors: String, _ output: @autoclosure () -> String
) -> Refused {
  let lines = why(errors.isEmpty ? output() : errors)
  let said = "\(named(words)) ended with \(end.whatHappened)"
  return Refused(lines.isEmpty ? said : "\(lines)\n\(said)", end: end)
}

/// Has the program write what it prints into the file at `path` by itself, to the byte and with nothing of it in memory;
/// refused as `answer` is. A file that takes no more bytes, as on a full disk, ends the program with an error only where it
/// is the program's own standard output: git diff --output=<file> ends with 0 and says nothing.
package func write(
  whatIsPrintedBy words: [String], to path: String, in folder: String,
  environment: ProgramEnvironment = .ofThisProcess(), reading input: String = "/dev/null"
) throws {
  try inFolder { scratch in
    let errors = "\(scratch)/errors"
    let end = try Running(
      words, in: folder, environment: environment, input: input, output: .file(path),
      errors: .file(errors)
    ).wait()
    guard end == .exited(0) else {
      throw refusal(
        of: words, end, saying: try printed(by: words, to: errors, whichEndedWith: end), "")
    }
  }
}

/// Gives `look` the lines the program prints, for a list that nothing bounds, until it answers true: the rest is then not
/// read. The program runs to its end first, its output in a file, of which little is in memory at once (`BytesRead`). It
/// is for git's lists alone, whose errors are never on its output, so of a refusal
/// the errors are read and not the output, which nothing bounds.
package func eachLine(
  printedBy words: [String], in folder: String, until look: (_ line: String) throws -> Bool
) throws {
  try inFolder { scratch in
    let (output, errors) = ("\(scratch)/output", "\(scratch)/errors")
    let end = try Running(words, in: folder, output: .file(output), errors: .file(errors)).wait()
    guard end == .exited(0) else {
      throw refusal(
        of: words, end, saying: try printed(by: words, to: errors, whichEndedWith: end), "")
    }
    var bytes = try BytesRead(file: output, printedBy: words)
    while let line = try bytes.part(endedBy: UInt8(ascii: "\n")) {
      if try look(String(decoding: line, as: UTF8.self)) { return }
    }
  }
}

/// How a program ended, what it wrote on its output, and apart from that what it wrote on its errors, which may be a warning beside
/// an answer: the library's `attemptInBytes`, of a program that a gate may start. The output is a text all the same, which has
/// U+FFFD in place of bytes that are no UTF-8, as a path or a message that git lists may hold them. A program that writes
/// more than the library's `programOutputBound` on either is ended and refused. `input` is the path of the file that it reads.
package func attempt(
  _ words: [String], in folder: String? = nil, environment: ProgramEnvironment = .ofThisProcess(),
  input: String = "/dev/null", stoppingAfter bound: Duration = programTimeBound
) throws -> (end: End, output: String, errors: String) {
  let (end, output, errors) = try ofAGate(words, environment: environment) { environment in
    try sayingWhatIsReadAtMost(of: words, programOutputBound) {
      try keepingWhatIsNotReadBack {
        try ProcessRunner.attemptInBytes(
          words, in: folder, environment: environment, input: input, stoppingAfter: bound)
      }
    }
  }
  return (end, trimmedText(of: Data(output)), errors)
}

/// As `attempt`, for what the library's own call does not do: a program that writes much runs on to an end of its own or to
/// its bound of time, and a caller knows a stream that is too long from every other refusal. The library ends a program that
/// writes past its bound, and says by no value that this is why it refuses one that had ended by itself. Here neither is read
/// further than the piece that passes `most` bytes, whatever its size, and where one gives more neither is given, and
/// `WroteTooMuch` is thrown with the end and the stream. `ended` is given the end before anything of the two is looked at, for a
/// caller that has to end what may still write there, and nothing is where it throws: what fails after that, as a stream that
/// cannot be read back or the folder that cannot be removed, is thrown with no end, for a caller to which the end says something
/// all the same. With `endingWhatItLeft` what the program left in its group is ended before `ended` is called, which is not called
/// where that may still run: a `Refused` with the program's `end` and `mayStillRun` is thrown then.
package func attemptTellingItsEnd(
  _ words: [String], in folder: String? = nil, environment: ProgramEnvironment = .ofThisProcess(),
  stoppingAfter bound: Duration, readingAtMost most: Int, endingWhatItLeft: Bool = false,
  ended: (End) throws -> Void
) throws -> (end: End, output: String, errors: String) {
  try attemptByFiles(words, readingAtMost: most) { output, errors in
    let program = try Running(
      words, in: folder, environment: environment, output: .file(output), errors: .file(errors))
    let end =
      endingWhatItLeft
      ? try program.waitThenEndWhatItLeft(stoppingAfter: bound)
      : try program.wait(stoppingAfter: bound)
    try ended(end)
    return end
  }
}

/// As `attempt`, of a program of the cleanup's, which a signal neither keeps from its start nor ends: it runs until its bound,
/// or for as long as `timeForACleanup` gives it once a signal came, and is refused where that is nothing.
private func attemptInTheCleanup(
  _ words: [String], in folder: String?, environment: ProgramEnvironment,
  stoppingAfter bound: Duration, within grace: Duration
) throws -> (end: End, output: String, errors: String) {
  try refuseACleanupWithNoTimeLeft(words, within: grace)
  return try attemptByFiles(words, readingAtMost: programOutputBound) { output, errors in
    try Running(
      words, in: folder, environment: environment, output: .file(output), errors: .file(errors),
      endingWithin: timeACleanupHasToEnd, atASignal: .runsAsCleanup
    ).waitInTurns(stoppingAfter: bound, within: grace)
  }
}

func refuseACleanupWithNoTimeLeft(_ words: [String], within grace: Duration = graceOfAGate) throws {
  if try timeForACleanup(programTimeBound, since: timeSinceTheSignal(), within: grace) != nil {
    return
  }
  throw Refused(
    "\(named(words)) is not started, as a gate has ended \(grace.inSeconds) after a signal, and too little is left of that"
  )
}

/// What `run`, which starts the program with the files of its two streams and waits for it, gives as its end, with the two.
private func attemptByFiles(
  _ words: [String], readingAtMost most: Int,
  run: (_ output: String, _ errors: String) throws -> End
) throws -> (end: End, output: String, errors: String) {
  try inFolder { scratch in
    let output = "\(scratch)/output"
    let errors = "\(scratch)/errors"
    let end = try run(output, errors)
    func read(_ stream: String, _ path: String) throws -> String {
      guard let text = try printed(by: words, to: path, whichEndedWith: end, atMost: most) else {
        throw WroteTooMuch(end: end, stream: stream, most: most)
      }
      return text
    }
    return (end, try read("output", output), try read("error", errors))
  }
}

/// A program wrote more on one of its two streams than its caller reads of it.
package struct WroteTooMuch: Error, CustomStringConvertible {
  package let end: End
  package let stream: String
  package let most: Int

  package var description: String {
    "it ended with \(end.whatHappened) and wrote more on standard \(stream) than the \(most) bytes that are read"
  }
}

/// How a program ended, and all it wrote on its output and its errors as the two came: the library's `attemptInOneLog`, of a program
/// that a gate may start. It is for a reader, and for a look through a log: what a program answers is `attempt`'s, `answer`'s and
/// `answerWhereItPasses`'s to give.
package func attemptInOneLog(
  _ words: [String], in folder: String? = nil, environment: ProgramEnvironment = .ofThisProcess(),
  input: String = "/dev/null", outputUpTo bytes: Int = programOutputBound,
  stoppingAfter bound: Duration = programTimeBound
) throws -> (end: End, log: String) {
  let ended = try ofAGate(words, environment: environment) { environment in
    try sayingWhatIsReadAtMost(of: words, bytes) {
      try keepingWhatIsNotReadBack {
        try ProcessRunner.attemptInOneLog(
          words, in: folder, environment: environment, input: input, outputUpTo: bytes,
          stoppingAfter: bound)
      }
    }
  }
  // an XCTest's alone has no reader of its own, as Swift Testing's counts have
  RunTimer.current?.tests(in: ended.log)
  return ended
}

/// Has the refusal of a program that printed more than `most` bytes say what who runs a gate can do about it: the library's
/// names arguments of its calls. It tells that refusal by no value where the program ended by itself, so by its words, which
/// `aProgramThatPrintsMoreThanIsReadIsRefusedWithWhatItsReaderCanDo` holds.
private func sayingWhatIsReadAtMost<Made>(
  of words: [String], _ most: Int, _ work: () throws -> Made
) throws -> Made {
  do { return try work() } catch let refused as Refused {
    let said = "\(refused)"
    guard let bound = said.range(of: ", more than the \(most) of outputUpTo:, ") else {
      throw refused
    }
    let howItEnded =
      if case .stoppedByThisProcess(let stop) = refused.end {
        "\(named(words)) ended with \(stop.whatHappened). It printed "
      } else {
        "\(said[..<bound.lowerBound]), "
      }
    throw refused.replacingDescription(
      with:
        "\(howItEnded)more than the \(most) bytes that are read of what a program prints, and a part of it is not given as "
        + "the whole: run it by hand to see what it prints, and mend that, or have it print less, by its own settings or by "
        + "fewer files that it looks at")
  }
}

/// Where the library leaves the folder that a program printed into, as it could not be read or removed, its refusal tells how
/// the folder is read. The run's own folder, in which it stands, is removed as the run ends: so it is marked as one that stays.
private func keepingWhatIsNotReadBack<Made>(_ work: () throws -> Made) throws -> Made {
  do { return try work() } catch let refused as Refused {
    guard let folder = refused.folderOfWhatWasPrinted else { throw refused }
    // said here too, as a caller may drop the refusal
    tellOfWhatIsLeft(
      "the folder \(folder), which holds what a program printed and could not be read or removed",
      say: say)
    throw refused.replacingDescription(with: "\(refused)\(keep(folder))")
  }
}

/// A cleanup's program: the first signal neither keeps it from its start nor ends it, so
/// one that hangs runs until its bound, which each caller gives by what the program does, but after a signal no longer than
/// until it can be ended within `grace`, which is another in a test alone. Nil where it gave no end, as
/// one that did not start, or for which that left no time. It throws for no signal: work that goes on after it and starts no program calls
/// `refuseIfInterrupted()` first.
package func attemptOfACleanup(
  _ words: [String], in folder: String? = nil, stoppingAfter bound: Duration,
  within grace: Duration = graceOfAGate
) -> (end: End, output: String, errors: String)? {
  try? attemptInTheCleanup(
    words, in: folder, environment: .ofThisProcess(), stoppingAfter: bound, within: grace)
}

package func passing(
  _ words: [String], in folder: String? = nil, environment: ProgramEnvironment = .ofThisProcess(),
  stoppingAfter bound: Duration = programTimeBound, marks: [String] = failureMarks, fix: String,
  passed: (String) -> Bool = { _ in true }
) throws {
  let (end, output) = try attemptInOneLog(
    words, in: folder, environment: environment, stoppingAfter: bound)
  guard end == .exited(0), passed(output) else {
    let said = end == .exited(0) ? fix : "\(named(words)) ended with \(end.whatHappened): \(fix)"
    throw Refused(
      failure(output, why: why(output, marks: marks), said: said),
      end: end == .exited(0) ? nil : end)
  }
}

/// What a line that says why a build or a test run failed holds, Swift's, with the marks of SF Symbols too, and Go's.
package let failureMarks =
  [
    "✘", "\u{100884}", "error:", "Test run with", "--- FAIL", "FAIL\t", "panic:",
    asItHung,
  ] + marksOfMoreOfAnIssue.map(String.init)

/// Whether a line holds a mark and tells no failure: Swift Testing's of its version and the platform, and an app's in
/// the system's log, `2026-12-16 02:11:05.123 App[812:9931] …`, where an error is often a service the simulator lacks.
private func isOfNoFailure(_ line: Substring) -> Bool {
  line.prefixMatch(
    of: /\u{200B}*[↳\u{100135}]\ +(?:Testing\ Library\ Version|Target\ Platform):\ /) != nil
    || line.prefixMatch(of: /\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+\S* \S+\[\d+:\w+\]\s/) != nil
}

/// How many lines of an issue's description past its own line are kept with it: the first, as a program's own words
/// come first, and the whole output stays in the file `kept` names.
package let issueLinesKept = 100

/// The lines after each Swift Testing issue shown, up to its next line or `issueLinesKept` of them: a caught error's
/// description runs on past a newline, as a program's own words do in it.
private func descriptions(of issues: [Int], in lines: [Substring]) -> [Int] {
  issues.filter {
    lines[$0].contains(" recorded an issue") && lines[$0].contains(/[✘\u{100884}]\ +Test\ /)
  }
  .flatMap { issue in
    lines.indices[(issue + 1)...].prefix { at in !beginsWithAMark(lines[at].drop { $0 == " " }) }
      .prefix(issueLinesKept)
  }
}

/// The lines that hold a mark, the first 60 and the last 20 of them, each issue's description after it, and the last
/// lines whatever they hold, as a cause no mark names is printed last: 10 beside marked ones, 30 when none is marked.
/// What is left out is said first. A key in it is told by its kind, read before lines are left out, as a private key's
/// body without its first line is known for none. `theLines` is what they are, as that says it.
package func why(
  _ output: String, marks: [String] = failureMarks, of theLines: String = "lines printed"
) -> String {
  let output = withoutKeys(output)
  let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
  let marked = lines.indices.filter { at in
    marks.contains { lines[at].contains($0) } && !isOfNoFailure(lines[at])
  }
  let issues = marked.indices.filter { $0 < 60 || $0 >= marked.count - 20 }.map { marked[$0] }
  let shown = Set(
    issues + descriptions(of: issues, in: lines) + lines.indices.suffix(marked.isEmpty ? 30 : 10))
  let said = shown.sorted().map { String(lines[$0]) }
  if said.count == lines.count { return output }
  let markedLeft = marked.filter { !shown.contains($0) }.count
  let left =
    "(\(lines.count - said.count) of the \(lines.count) \(theLines) are left out, \(markedLeft) of them marked as a "
    + "failure's)"
  return ([left] + said).joined(separator: "\n")
}

/// What a program printed stands in its file, or did, and this process cannot read it: `inFolder` leaves the folder of
/// that file then.
private struct NotReadBack: Error {
  /// With the file and why it is not read, and nothing of the folder.
  package let description: String
}

/// What the program `words` printed to `path`, a file of a folder `inFolder` gave, which leaves that folder where it cannot
/// be read, and says how the program ended.
package func printed(by words: [String], to path: String, whichEndedWith end: End) throws -> String
{
  try readBack(from: path, printedBy: words, whichEndedWith: end) { try trimmedText(ofFile: path) }
}

/// The same, nil where the file gives more than `most` bytes: it is read no further than the piece that passes them.
private func printed(
  by words: [String], to path: String, whichEndedWith end: End, atMost most: Int
) throws -> String? {
  try readBack(from: path, printedBy: words, whichEndedWith: end) {
    var bytes = Data()
    try eachPiece(ofFile: path) { piece in
      bytes += piece
      return bytes.count <= most
    }
    return bytes.count <= most ? trimmedText(of: bytes) : nil
  }
}

private func readBack<Text>(
  from path: String, printedBy words: [String], whichEndedWith end: End, _ read: () throws -> Text
) throws -> Text {
  do { return try read() } catch {
    let why = (error as? NotRead)?.why ?? "\(error)"
    throw NotReadBack(
      description:
        "\(named(words)) ended with \(end.whatHappened), but what it printed cannot be read from \(path): \(why): where that says that too "
        + "many files are open, \(howToAllowMoreOpenFiles)")
  }
}

/// A folder of this call's own, which no other user can open, as what a program prints stands in it; deleted after, unless
/// what was `printed` there cannot be read. A refusal that tells of a folder left holds no end, as some callers take one
/// for the program's answer and say nothing of the refusal.
package func inFolder<Result>(_ work: (String) throws -> Result) throws -> Result {
  let folder = try newFolderOfACall()
  let result: Result
  do {
    result = try work(folder)
  } catch let notRead as NotReadBack {
    let amiss = keep(folder)
    // said here too, as a caller may drop the refusal
    tellOfWhatIsLeft(
      "the folder \(folder), which holds what a program printed and could not be read", say: say)
    throw Refused(
      "\(notRead.description). The folder \(folder) is not removed, so that it can be read there: rm -rf \(quotedForTheShell(folder)) removes "
        + "it after that\(amiss)")
  } catch {
    do {
      try removeFolder(folder)
    } catch let removal {
      let amiss = keep(folder)
      tellOfTheEnd(left: "the folder \(folder), which cannot be removed: \(removal)")
      throw Refused("\(error); and \(folder) cannot be removed: \(removal)\(amiss)")
    }
    throw error
  }
  do {
    try removeFolder(folder)
  } catch {
    let amiss = keep(folder)
    throw Refused("\(folder) cannot be removed: \(error)\(amiss)")
  }
  return result
}

/// Made by mkdtemp, whose names differ with no file left to open too, where each `UUID()` is the same one.
///
/// Its path goes through no link, no `..` and no `//`, however the temporary folder is written: swift-format never ends on
/// a file whose path goes through `..`, and ktfmt names one whose path holds `//` by another path than it was given.
private func newFolderOfACall() throws -> String {
  let temporary = try temporaryFolderThatIsThere()
  let wanted = "\(try realPath(temporary))/\(beginningOfAFoldersName())-XXXXXX"
  var template = Array(wanted.utf8CString)
  guard let made = unsafe mkdtemp(&template) else {
    let why = systemsWords()
    throw Refused(
      "cannot make the folder \(wanted), whose XXXXXX mkdtemp fills in: \(why): where that name is in order, look at the "
        + "temporary folder \(temporary) with ls -ld, and at the room left there with df -h")
  }
  return unsafe String(cString: made)
}

/// `path`, which names what is there, with every link followed: macOS's `/private` stays in it, which URL's
/// `resolvingSymlinksInPath` takes off.
package func realPath(_ path: String) throws -> String {
  guard let resolved = unsafe realpath(path, nil) else {
    throw Refused("cannot resolve the path \(path): \(systemsWords())")
  }
  defer { unsafe free(resolved) }
  return unsafe String(cString: resolved)
}

/// Removes the folder of a run in a container or of a review that has ended, in which a program may have taken its own right
/// to a folder away. One that is left is named in a signal's last line.
package func removeFolderWithRightsTaken(_ folder: String) throws {
  do {
    try removeFolder(folder, givingRightsBack: true)
  } catch {
    tellOfTheEnd(left: "the folder \(folder), which cannot be deleted: \(error)")
    throw error
  }
}

/// The two paths by which a program may name `path`, of a folder of the temporary folder, whichever of them it is: macOS's
/// temporary folder is a link, `/var/…` to `/private/var/…`. The longer is first, as the other stands in it.
private func bothPaths(of path: String) -> [String] {
  let bare = path.hasPrefix("/private/") ? String(path.dropFirst("/private".count)) : path
  return ["/private\(bare)", bare]
}

/// `said`, what a program that was given copies says, with `folder`, that of the copies, taken off each path in it, by
/// whichever of its two paths the program names it: the folder is gone once this is read.
package func withoutTheFolder(_ folder: String, in said: String) -> String {
  bothPaths(of: folder).reduce(said) { $0.replacingOccurrences(of: $1, with: "") }
}

func newFolder(for part: String) -> URL {
  let name = [beginningOfAFoldersName(), part, UUID().uuidString]
  return URL(fileURLWithPath: temporaryFolder()).appending(path: name.joined(separator: "-"))
}

/// The name of `path`, the folder this process is in, and this process's number, by which one that is left is told. It is
/// one folder's name, with no slash: `/`, in which launchd starts a job that names no folder, is `root` there, and a folder
/// that is gone, which has no path, is `gone`.
func beginningOfAFoldersName(
  in path: String = folderOfTheGate
) -> String {
  let last = URL(fileURLWithPath: path).lastPathComponent
  let here = path.isEmpty ? "gone" : last == "/" ? "root" : last
  return "gate-\(here)-\(getpid())"
}

/// A program's output need be no UTF-8.
func trimmedText(ofFile path: String) throws -> String {
  trimmedText(of: try bytes(ofFile: path))
}

/// All the file holds, wherever it was read to before.
func trimmedText(of file: FileHandle) throws -> String {
  try file.seek(toOffset: 0)
  return trimmedText(of: try file.readToEnd() ?? Data())
}

func trimmedText(of output: Data) -> String {
  var text = Substring(decoding: output, as: UTF8.self)
  while text.last?.isNewline == true {
    text.removeLast()
  }
  return String(text)
}
