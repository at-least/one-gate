import Foundation

@testable import OneGate
@testable import OneGateSteps

/// What `work` makes, and where it throws, the end of this process with the error said.
func exitOnError<Made>(_ work: () throws -> Made) -> Made {
  do {
    return try work()
  } catch {
    if let status = interruptedStatus {
      sayHowASignalEndedIt()
      exit(status)
    }
    say(.failed("gate: \(error)"))
    exit(1)
  }
}

/// The most memory this process has held, in bytes.
func mostMemoryHeld() -> Int {
  exitOnError {
    #if os(Linux)
      // of this program alone: getrusage tells of the process it was started from too
      let status = try String(contentsOfFile: "/proc/self/status", encoding: .utf8)
      let line = status.split(separator: "\n").first { $0.hasPrefix("VmHWM:") }
      guard let words = line?.split(whereSeparator: \.isWhitespace), words.count == 3,
        let kilobytes = Int(words[1])
      else { throw Refused("/proc/self/status names no VmHWM: \(status)") }
      return kilobytes * 1024
    #else
      var usage = rusage()
      guard unsafe getrusage(RUSAGE_SELF, &usage) == 0 else { throw Refused("getrusage failed") }
      return usage.ru_maxrss
    #endif
  }
}

/// A test's simulators, of what xcrun the PATH holds, whatever the system.
func simulators(heldIn holds: String) -> SimulatorPlaces {
  SimulatorPlaces(
    holds: holds, settledHolds: "\(holds)-settled", turn: "\(holds)-turn/\(simulatorTurn).lock",
    pause: 0, onlyOn: nil)
}

/// A clock for a step's bounds that stands still until each of `files` is there, however long the machine takes to come
/// there. From then on it is `later` seconds on, a minute where none is given, so that a bound of a few seconds that began
/// before runs out at the next look and one of `programTimeBound` does not, and it goes on as the system's does from when the
/// last of them came, so that the time before they were there is counted by no bound. When that was is asked of the files
/// themselves, their dates of modification, as nothing is kept from one asking to the next: a file there from the start counts
/// as having come then, one written again as having come the second time, and one dated ahead of the system's clock as just
/// now. Where it `standsStillAgain`, it stays `later` seconds on and goes no further.
func clock(
  until files: [String], standsStillAgain: Bool = false, later: Int = 60
) -> ClockOfBounds {
  let (start, began) = (ContinuousClock.now, Date.now)
  return {
    guard files.allSatisfy(FileManager.default.fileExists(atPath:)) else { return start }
    let later = start + .seconds(later)
    guard !standsStillAgain else { return later }
    let came = exitOnError { try files.compactMap { try modificationDate(of: $0) }.max() } ?? began
    return later + .seconds(max(0, max(came, began).distance(to: Date.now)))
  }
}

// A script starts what it runs by `&` with SIGINT ignored, and nohup with SIGHUP, and a run of the tests started so hands
// that on: no gate here would take the signal, and the program that sent it would spin until its bound. ProcessRunner reads
// which signals are ignored before this line, so with the three at their default this program begins anew, by its own words
// and in the same process. SIGPIPE is left as it came. No test starts it with one of the three ignored to see it stay so;
// one that does is to be left out here by its place.
let wereIgnored = [SIGINT, SIGTERM, SIGHUP].filter {
  let before = signal($0, SIG_DFL)
  return unsafe unsafeBitCast(before, to: Int.self) == unsafeBitCast(SIG_IGN, to: Int.self)
}
if !wereIgnored.isEmpty {
  let program = exitOnError { try ownProgram() }
  unsafe execv(program, CommandLine.unsafeArgv)
  fatalError("\(program) did not begin anew: \(systemsWords())")
}

// Nothing here asks for the signals to be handled: the gate does.
let place = CommandLine.arguments.dropFirst().first ?? ""
if place == "holds-lock" {
  // holds the lock named, says so in the file given by its own process's number, and ends; where a second file is given,
  // once that is there, or fifteen minutes later, so that none is left of a test that failed
  let words = CommandLine.arguments.dropFirst(2)
  exitOnError { try holdTheGateLock(named: words.first ?? "", givingWay: false, say: say) }
  exitOnError {
    try Data("\(getpid())".utf8).write(
      to: URL(fileURLWithPath: words.dropFirst().first ?? ""), options: .atomic)
  }
  if let other = words.dropFirst(2).first {
    let limit = ContinuousClock.now + .seconds(900)
    while !FileManager.default.fileExists(atPath: other), ContinuousClock.now < limit {
      usleep(10_000)
    }
  }
  exit(0)
}
if place == "takes-its-turn" {
  // waits for the lock named, and adds the word after it as a line to the file after that while it holds the lock
  let words = Array(CommandLine.arguments.dropFirst(2))
  exitOnError {
    try holdTheGateLock(named: words[0], givingWay: false, say: say)
    try append(words[1], to: words[2])
  }
  exit(0)
}
if place == "signalled-as-it-waits" {
  // waits for the file given, a SIGTERM coming from within what says its first line
  let path = CommandLine.arguments.dropFirst(2).first ?? ""
  exit(
    saidWhenSignalled {
      exitOnError {
        try whileHolding(path, what: "the kite") { line in
          say(line)
          kill(getpid(), SIGTERM)
        } _: {
        }
      }
      return 0
    })
}
if place == "signalled-as-packages-are-looked-at" {
  // looks at a folder of packages of the checkout given, a SIGTERM coming from within the look, and says what ended it
  let checkout = CommandLine.arguments.dropFirst(2).first ?? ""
  exit(
    saidWhenSignalled {
      do {
        try installingOneAtATime(
          in: checkout, say: say,
          isWhole: {
            kill(getpid(), SIGTERM)
            throw Refused("the look was cut short")
          }, lookAndInstall: { print("installs") })
      } catch { print("ended with: \(error)") }
      return 0
    })
}
if place == "waits-for-lock" {
  // waits for the lock named, a SIGTERM going to another thread than the one that waits, as macOS may give it
  let name = CommandLine.arguments.dropFirst(2).first ?? ""
  exit(
    saidWhenSignalled {
      Thread.detachNewThread { while true { sleep(60) } }
      var held = sigset_t()
      unsafe sigemptyset(&held)
      unsafe sigaddset(&held, SIGTERM)
      unsafe pthread_sigmask(SIG_BLOCK, &held, nil)
      exitOnError { try holdTheGateLock(named: name, givingWay: false, say: say) }
      return 0
    })
}
if place == "tells-of-a-gate-inside" {
  // prints the file, given here, of a gate inside this one, as those that wait for this one are told it
  let file = CommandLine.arguments.dropFirst(2).first ?? ""
  during("the try", inside: file) { print(workNow()?.inside ?? "none") }
  exit(0)
}
if place == "places-side-by-side" {
  // where the gate says it is: as two threads each wait, as the one that began first has ended, and once both have
  // each thread waits at the other's signal alone, so neither takes one of its own, however long the other is held up
  let (ofTheFirst, ofTheSecond) = (DispatchSemaphore(value: 0), DispatchSemaphore(value: 0))
  during("the check") {
    _ = eachOnAThread([1, 2], atMost: 2) { item in
      if item == 1 {
        during("the wait 1") {
          ofTheFirst.signal()
          ofTheSecond.wait()
        }
        print(workNow()?.text ?? "none")
        ofTheFirst.signal()
      } else {
        ofTheFirst.wait()
        during("the wait 2") {
          print(workNow()?.text ?? "none")
          ofTheSecond.signal()
          // until the first has said where the gate is then
          ofTheFirst.wait()
        }
      }
    }
    print(workNow()?.text ?? "none")
  }
  print(workNow()?.text ?? "none")
  exit(0)
}
if place == "gives-way" {
  // holds the lock named as a run that gives way does, says so in the file given, and ends when another run waits
  let words = CommandLine.arguments.dropFirst(2)
  let part = Part("held", kinds: [.run], tools: []) { (steps) throws(PartStopped) in
    try steps.step("waits", of: [.run], with: []) {
      try Data().write(to: URL(fileURLWithPath: words.dropFirst().first ?? ""))
      try run(["sleep", "900"], output: .ofThisProcess, errors: .ofThisProcess)
    }
  }
  exitOnError { try holdTheGateLock(named: words.first ?? "", givingWay: true, say: say) }
  exit(runGate([part], repository: FileManager.default.currentDirectoryPath, run: .all))
}
if place == "due" {
  // one-gate due with the words after, then the most memory this process has held, in bytes, as the last line
  let ended = exitOnError {
    try sayWhatIsDue(
      Array(CommandLine.arguments.dropFirst(2)), from: FileManager.default.currentDirectoryPath,
      say: say)
  }
  print("held at most \(mostMemoryHeld())")
  exit(ended)
}
if place == "output-told" {
  // the message of a run each of whose tries printed the log given and named no step, then the most memory
  let log = CommandLine.arguments.dropFirst(2).first ?? ""
  exitOnError {
    let run = try wholeRun(by: "one-gate", recordBefore: RecordBefore(tree: "", lines: 0)) { _, _ in
      GateRun(end: .exited(1), log: log, stopped: .nowhereItNames)
    }
    print(message(of: run, named: "A run", inPlaceOfAMend: nil, also: "", commits: ""))
  }
  print("held at most \(mostMemoryHeld())")
  exit(0)
}
if place == "found-by-a-reviewer" {
  // how many points and proofs are read of the folder given, whose reviewer says that it raised so many, or was cut short
  // where no number is given, and what is left out, or why it is refused, then the most memory
  let words = Array(CommandLine.arguments.dropFirst(2))
  do {
    let answer = try inFolder {
      try foundAnswer(
        in: words.first ?? "", takingProofsTo: "\($0)/proofs",
        raised: words.dropFirst().first.flatMap(Int.init),
        withoutValuesOf: [:])
    }
    print(
      "\(answer.points.count) points, \(answer.points.reduce(0) { $0 + $1.proofs.count }) proofs")
    for left in answer.leftOut { print(left) }
  } catch { print(error) }
  print("held at most \(mostMemoryHeld())")
  exit(0)
}
if place == "log-of-strace" {
  // the files of the repository /r, given by the words after the log's, that a step of no reads opened by strace's log,
  // then the most memory
  let words = CommandLine.arguments.dropFirst(2)
  let step = StepRan(
    part: "p", step: "s", isACheck: false, reads: [], began: 0, ended: .greatestFiniteMagnitude)
  var notInReads = FilesNotInReads(
    [step], files: Set(words.dropFirst()), root: "/r", built: { _, _ in [] },
    testTargets: { _ in [] })
  exitOnError { try eachOpened(inLog: words.first ?? "") { try notInReads.see($0) } }
  for file in (notInReads.found.first?.files.keys.sorted() ?? []) { print(file) }
  print("held at most \(mostMemoryHeld())")
  exit(0)
}
if place == "git-crypt" {
  // the places of the commit's files of git-crypt's in plaintext, how many files were asked for, then the most memory
  let found = exitOnError {
    try filesOfGitCrypt(
      committedBy: [CommandLine.arguments.dropFirst(2).first ?? ""],
      repository: FileManager.default.currentDirectoryPath)
  }
  for place in found.inPlaintext { print(place) }
  print("asked for \(found.asked)\nheld at most \(mostMemoryHeld())")
  exit(0)
}
if place == "reads" {
  // what the program named prints, and asks itself to end at the first line: the program has 1 s to end then
  exitOnError {
    try reading(
      whatIsPrintedBy: [CommandLine.arguments.dropFirst(2).first ?? ""],
      in: FileManager.default.currentDirectoryPath, endingWithin: .seconds(1)
    ) { bytes in
      while try bytes.part(endedBy: UInt8(ascii: "\n")) != nil { kill(getpid(), SIGTERM) }
    }
  }
  exit(0)
}
if place == "finds" {
  print(exitOnError { try programOnPath(CommandLine.arguments.dropFirst(2).first ?? "") })
  exit(0)
}
if place == "says-then-killed" {
  say(.passed("said before the kill"))
  raise(SIGKILL)
}
if place == "crashes-as-it-exits" {
  // loads the program of a test bundle, as Xcode's xctest does, and crashes once its work is done
  let bundle = CommandLine.arguments.dropFirst(2).first ?? ""
  exitOnError {
    guard unsafe dlopen(bundle, RTLD_NOW) != nil else {
      throw Refused("dlopen loaded no \(bundle): \(unsafe String(cString: dlerror()))")
    }
  }
  atexit { abort() }
  exit(0)
}
if place == "simulator" {
  // a simulator held in the folder given, for the words after
  let words = Array(CommandLine.arguments.dropFirst(2))
  exit(
    exitOnError {
      try runOnASimulator(
        "iPhone 17 Pro", iOS: .newest, Array(words.dropFirst()), in: simulators(heldIn: words[0]),
        say: say)
    })
}
/// `one-gate simulator` for the words of `program`, its simulator held in the folder `holds` and its bounds by `clock`.
func runOnTheStandIn(
  _ program: ArraySlice<String>, heldIn holds: String, clock: ClockOfBounds,
  say: (Line) -> Void = say
) -> Never {
  exit(
    exitOnError {
      try runOnASimulator(
        "iPhone 17 Pro", iOS: .newest, Array(program), in: simulators(heldIn: holds), clock: clock,
        say: say)
    })
}
if place == "simulator-with-a-silence-at-each-look" {
  // as "simulator", with the folder holding the file "printed" after it. The clock of the bounds is first asked before the
  // program starts, and from the second time on waits until that is there, so what was printed before it is always read at a
  // later time than the first. Each asking stands one silence that a program is ended for past the one before, and adds a
  // byte to the file "asked" of that folder
  let words = Array(CommandLine.arguments.dropFirst(2))
  let start = ContinuousClock.now
  runOnTheStandIn(words.dropFirst(), heldIn: words[0]) {
    let folder = "\(words[0])/../.."
    return exitOnError {
      let asked = try textIfThere(ofFile: "\(folder)/asked") ?? ""
      while !asked.isEmpty, !FileManager.default.fileExists(atPath: "\(folder)/printed") {
        Thread.sleep(forTimeInterval: 0.01)
      }
      try "\(asked).".write(toFile: "\(folder)/asked", atomically: true, encoding: .utf8)
      return start + .seconds(asked.count * (secondsOfSilenceOnASimulator + 1))
    }
  }
}
if place == "simulator-a-minute-later" {
  // as "simulator", with a file named before the program: a minute goes by on the clock of the bounds as that comes to be
  // there
  let words = Array(CommandLine.arguments.dropFirst(2))
  runOnTheStandIn(
    words.dropFirst(2), heldIn: words[0], clock: clock(until: [words[1]], standsStillAgain: true))
}
if place == "simulator-with-a-disk-full-for-a-while" {
  // as "simulator", with descriptors of this process before the program, as "1,2": they are of /dev/full from the first
  // asking for the clock of the bounds, which is before the program starts, and of what they were again by the next line said
  let words = Array(CommandLine.arguments.dropFirst(2))
  let streams = words[1].split(separator: ",").compactMap { Int32($0) }
  let before = streams.map { fcntl($0, F_DUPFD_CLOEXEC, 100) }
  runOnTheStandIn(words.dropFirst(2), heldIn: words[0]) {
    let full = unsafe open("/dev/full", O_WRONLY | O_CLOEXEC)
    guard full >= 0 else { exit(3) }
    for stream in streams { dup2(full, stream) }
    close(full)
    return .now
  } say: { line in
    for (stream, before) in zip(streams, before) { dup2(before, stream) }
    say(line)
  }
}
if place == "two-simulators-of-one-turn" {
  // the second's work fails; says whether the turn is held once the first is deleted
  struct Planted: Error {}
  let places = simulators(heldIn: CommandLine.arguments[2])
  exitOnError {
    try inOneTurnForSimulators("iPhone 17 Pro", iOS: .newest, in: places) { turn in
      try turn.withOne { say(.passed("works on \($0.udid)")) }
      let lock = unsafe open(places.turn, O_RDWR | O_CLOEXEC)
      // of a file that is not there flock fails too
      say(.passed("held between them: \(lock >= 0 && flock(lock, LOCK_EX | LOCK_NB) != 0)"))
      do { try turn.withOne { _ in throw Planted() } } catch is Planted {}
    }
  }
  exit(0)
}
if place == "steps-on-simulators" {
  // every step of the folder's one-gate.json, their simulators held in the folder given; with a lock's name after it, as
  // a run does that gives way to another that waits for that lock
  let words = Array(CommandLine.arguments.dropFirst(2))
  let repository = FileManager.default.currentDirectoryPath
  let parts = exitOnError {
    if let lock = words.dropFirst().first {
      try holdTheGateLock(named: lock, givingWay: true, say: say)
    }
    return try descriptionOfTheGate(in: repository, asked: ["test"])
      .gateParts(simulators: simulators(heldIn: words[0]))
  }
  exit(saidWhenSignalled { runGate(parts, repository: repository, run: .all) })
}
if place == "steps-that-hang" {
  // every step of the folder's one-gate.json, its bounds running out once each file named after it is there and no sooner,
  // from when the clock goes on as the system's does; a word later=<seconds> is how far the clock is then, a minute where
  // none is given
  let words = Array(CommandLine.arguments.dropFirst(2))
  let later =
    words.first { $0.hasPrefix("later=") }.flatMap { Int($0.dropFirst("later=".count)) } ?? 60
  let files = words.filter { !$0.hasPrefix("later=") }
  let repository = FileManager.default.currentDirectoryPath
  let parts = exitOnError {
    try descriptionOfTheGate(in: repository, asked: ["test"])
      .gateParts(clock: clock(until: files, later: later))
  }
  exit(saidWhenSignalled { runGate(parts, repository: repository, run: .all) })
}
if place == "asks-the-clock" {
  // asks the clock of the bounds that stands still until the file given is there (`clock(until:)`), before the file is, at
  // its start and again once the seconds after it have gone by, makes the file, and asks the clock once more. Says how far
  // the clock went between the first two askings (stood), when the file was made from the start (made), what the clock
  // answered the last time from its start past the later seconds given (after), and how long before and after that asking the
  // file came by its own date (since, since-again), by which the answer is to be judged
  let words = Array(CommandLine.arguments.dropFirst(2))
  exitOnError {
    guard words.count == 3, let lets = TimeInterval(words[1]), let later = Int(words[2]) else {
      throw Refused("asks-the-clock takes <file> <seconds to let go by> <later seconds>")
    }
    func seconds(_ time: Duration) -> Double {
      Double(time.components.seconds) + Double(time.components.attoseconds) / 1e18
    }
    func sinceTheFileCame() throws -> Double {
      guard let came = try modificationDate(of: words[0]) else {
        throw Refused("\(words[0]) has no date of modification")
      }
      return came.distance(to: .now)
    }
    let began = ContinuousClock.now
    let clock = clock(until: [words[0]], later: later)
    let start = clock()
    Thread.sleep(forTimeInterval: lets)
    let stood = seconds(clock() - start)
    try Data().write(to: URL(fileURLWithPath: words[0]))
    let made = seconds(ContinuousClock.now - began)
    let since = try sinceTheFileCame()
    let after = seconds(clock() - start) - Double(later)
    let sinceAgain = try sinceTheFileCame()
    for (name, value) in [
      ("stood", stood), ("made", made), ("since", since), ("after", after),
      ("since-again", sinceAgain),
    ] {
      print("\(name) \(value)")
    }
  }
  exit(0)
}
if place == "all-of-one-part" {
  // of the folder's one-gate.json the one part named, as a run of all of it, which keeps what it ships and records its pass
  let repository = FileManager.default.currentDirectoryPath
  let parts = exitOnError {
    try descriptionOfTheGate(in: repository, asked: ["test"]).gateParts()
      .filter { $0.name == CommandLine.arguments[2] }
  }
  exit(saidWhenSignalled { runGate(parts, repository: repository, run: .all) })
}
if place == "steps-on-simulators-a-minute-later" {
  // every step of the folder's one-gate.json, their simulators held in the folder given, a minute going by on the clock
  // of their bounds as the file after it comes to be there
  let words = Array(CommandLine.arguments.dropFirst(2))
  let repository = FileManager.default.currentDirectoryPath
  let parts = exitOnError {
    try descriptionOfTheGate(in: repository, asked: ["test"]).gateParts(
      simulators: simulators(heldIn: words[0]),
      clock: clock(until: [words[1]], standsStillAgain: true))
  }
  exit(saidWhenSignalled { runGate(parts, repository: repository, run: .all) })
}
/// What `words` hold of the questions after Xcode's tests: the folder of macOS's reports of crashes; the seconds xcresulttool is
/// given to print the record, those each question of a crash is, those a report being written is, and those before macOS's
/// log is asked; the folder of that log, and the user whose crashes are looked for; whether OneGate is to take itself for one
/// in a sandbox, true or false.
func questions(_ words: [String]) -> QuestionsAfterXcodesTests {
  let seconds = words[1...4].map { Int($0) ?? 0 }
  return QuestionsAfterXcodesTests(
    reports: words[0], secondsForTheRecord: seconds[0], secondsForAnAnswer: seconds[1],
    secondsForAReport: seconds[2], secondsUntilTheLog: seconds[3], filesOfTheLog: words[5],
    user: UInt32(words[6]) ?? 0, isInASandbox: Bool(words[7]))
}
if place == "steps-of-xcodebuild" {
  // every step of the folder's one-gate.json, with the questions after its tests that the first eight words tell; a word after
  // them is the text that the names of the first step's tests to run hold, as a run by hand asks. The times of the run are kept
  // in the repository as a gate keeps them, by RunTimer, for a test to read what a step counted
  let words = Array(CommandLine.arguments.dropFirst(2))
  let repository = FileManager.default.currentDirectoryPath
  let parts = exitOnError {
    let whole = try descriptionOfTheGate(in: repository, asked: ["test"])
    var described = whole
    if words.count > 8, case .xcodebuildTest(var tests) = whole.parts[0].steps[0].kind {
      tests.filter = words[8]
      described.parts[0].steps[0].kind = .xcodebuildTest(tests)
    }
    return described.gateParts(of: whole, afterXcodesTests: questions(words))
  }
  let timer = RunTimer()
  let status =
    saidWhenSignalled {
      RunTimer.$current.withValue(timer) { runGate(parts, repository: repository, run: .all) }
    }
  if let times = timer.times(commit: nil, on: "macOS, Swift 1", passed: status == 0) {
    exitOnError {
      try times.keep(in: try RunTimes.file(in: try Repository(holding: repository)))
    }
  }
  exit(status)
}
if place == "crashes-in-the-log" {
  // what the log tells of crashes since the second given, by the questions that the words after it tell or, with none, those
  // of this machine: a line for each, its number, its process and the path of its report, and then the memory this took
  let words = Array(CommandLine.arguments.dropFirst(2))
  let log = exitOnError {
    try crashesInTheLog(
      since: Date(timeIntervalSince1970: Double(words[0]) ?? 0), tests: .now,
      asking: words.count > 1 ? questions(Array(words[1...])) : .ofThisMachine)
  }
  for crash in log.ended { print(crash.number, crash.process, crash.savedAs ?? "no report") }
  print("held at most \(mostMemoryHeld())")
  exit(0)
}
#if os(Linux)
  /// From here on this process can open no file; what is open stays open.
  @Sendable nonisolated func leaveNoFileToOpen() {
    // not 0, as poll then refuses to look at one file
    var none = rlimit(rlim_cur: 1, rlim_max: 1)
    unsafe setrlimit(__rlimit_resource_t(RLIMIT_NOFILE.rawValue), &none)
  }
  if place == "folders-with-no-file-left" {
    // makes two, one after the other, and prints each
    leaveNoFileToOpen()
    for _ in 1...2 { try? inFolder { print($0) } }
    exit(0)
  }
  if place == "ends-a-silent-run" {
    // runs the script given, which is taken for silent once it has made `<file>.hangs`, the file being the word after, with
    // no file left to open from where it has made `<file>.opened`, and it is told of that by the first byte of `<file>.none`
    let words = Array(CommandLine.arguments.dropFirst(2))
    Thread.detachNewThread {
      while !FileManager.default.fileExists(atPath: "\(words[1]).opened") { usleep(10_000) }
      let none = unsafe open("\(words[1]).none", O_WRONLY | O_CREAT, 0o644)
      leaveNoFileToOpen()
      _ = unsafe write(none, "1", 1)
    }
    let ran = exitOnError {
      try attemptInOneLog(
        words, in: "/", environment: [:], stoppingAfter: programTimeBound, orSilentFor: 5,
        fix: "mend it",
        asItHangs: { try endOfHungSwiftTests($0, printingTo: $1, root: "/") },
        clock: clock(until: ["\(words[1]).hangs"]))
    }
    print("it ended with \(ran.end)")
    exit(0)
  }
  if place == "ends-a-gate-at-its-bound" {
    // as one-gate test --all --note --unattended does a gate that hangs, in the folder given, with no file left to open once it has started
    let folder = CommandLine.arguments[2]
    let ran = exitOnError {
      try runOfAGate(
        ["sleep", "900"], of: "kite", in: folder, logs: folder, stoppingAfter: .seconds(1),
        began: { _ in leaveNoFileToOpen() }, say: say)
    }
    print("the gate ended with \(ran.end.whatHappened)")
    exit(0)
  }
#endif
if place == "cleans-up-past-its-time" {
  // a program of the cleanup's that hangs and signals this process, and one after it, both of a gate that has ended 29 s
  // after a signal: of that 22 are the longest that the end of the first may take, and 5 are kept
  reportSignalsByTheGate()
  exitOnError { try handleSignals() }
  let hung = attemptOfACleanup(
    ["sh", "-c", "kill -TERM $PPID; exec sleep 900"], stoppingAfter: .seconds(900),
    within: .seconds(29))
  if case .stoppedByThisProcess(let stop) = hung?.end {
    print("the first was ended after \(stop.after?.inSeconds ?? "no bound")")
  }
  let next = attemptOfACleanup(["true"], stoppingAfter: .seconds(900), within: .seconds(29))
  print("the next \(next == nil ? "was not started" : "was started")")
  exit(0)
}
if place == "makes-a-folder" {
  // one of a call, named for the folder this program starts in, and prints it
  exitOnError { try inFolder { print($0) } }
  exit(0)
}
if place == "deletes-simulator" {
  // deletes the simulator named after the folder, as a gate does, but gives a shutdown or a delete that hangs a second,
  // and begins tries for as long as the test gives this program, which no machine is slow enough to reach. A test of a
  // bound gives its own after the name: act=5 is the seconds of each shutdown and each delete, list=1 those of each list,
  // whole=2 those after which no try is begun. With no-file-left as the last this process has no file left to open from
  // where it says that it waits for a simctl (on Linux)
  var words = CommandLine.arguments.dropFirst(3)
  let isLeftNoFile = words.last == "no-file-left"
  if isLeftNoFile { words.removeLast() }
  var bounds = DeletionBounds(act: 1, whole: Int(programTimeBound / .seconds(1)))
  for word in words.dropFirst() {
    exitOnError {
      let parts = word.split(separator: "=", maxSplits: 1)
      switch (parts.first, parts.count == 2 ? Int(parts[1]) : nil) {
      case ("act", let seconds?): bounds.act = seconds
      case ("list", let seconds?): bounds.list = seconds
      case ("whole", let seconds?): bounds.whole = seconds
      default:
        throw Refused(
          "\(word) is no bound of a deletion: write act=<seconds>, list=<seconds> or whole=<seconds>"
        )
      }
    }
  }
  let left = deleteAll(named: words.first ?? "", bounds: bounds) { line in
    say(line)
    #if os(Linux)
      if isLeftNoFile, "\(line)".contains(" and is waited for, ") { leaveNoFileToOpen() }
    #endif
  }.left
  print(left ?? "none is left")
  exit(left == nil ? 0 : 1)
}
if place == "asks-why-simctl-hangs" {
  // as of a simctl of the work's that hung, and then as of two of the cleanup's
  reportSignalsByTheGate()
  print("the work's: \(whySimctlHangs(atASignal: .endsAsWork, say: say))")
  print("the cleanup's: \(whySimctlHangs(atASignal: .runsAsCleanup, say: say))")
  print("the next of the cleanup's: \(whySimctlHangs(atASignal: .runsAsCleanup, say: say))")
  exit(interruptedStatus ?? 0)
}
#if os(Linux)
  if place == "ends-hung-tests" {
    // starts the program given, the file that its output goes to its one word, and ends it as a swift test that hangs once
    // it has made `<file>.ready`. When it was asked for its stacks, which it says by the file `<file>.asked`, this process
    // has no file left to open from there, but with "reads-files" after the two; with "signalled" as the last word it is
    // then sent a signal too. With "unnamed" it has none from before that end, so that the run's processes are never named
    let words = Array(CommandLine.arguments.dropFirst(2))
    let output = words[1]
    @Sendable nonisolated func wait(for file: String) {
      while !FileManager.default.fileExists(atPath: file) { usleep(10_000) }
    }
    exit(
      saidWhenSignalled {
        let (text, seen, stop) = exitOnError {
          let hung = try Running([words[0], output], output: .file(output), errors: .file(output))
          wait(for: "\(output).ready")
          let printed = try FileHandle(forReadingFrom: URL(fileURLWithPath: output))
          if words.last == "unnamed" { leaveNoFileToOpen() }
          Thread.detachNewThread {
            wait(for: "\(output).asked")
            if !words.contains("reads-files") { leaveNoFileToOpen() }
            if words.last == "signalled" { kill(getpid(), SIGTERM) }
          }
          return try endOfHungSwiftTests(hung, printingTo: printed, root: "/")
        }
        print("printed: \(text)")
        print("seen: \(seen)")
        print("stopped: \(stop)")
        return 0
      })
  }
#endif
/// One that runs no program of its own, as the stand-ins of a test take its place.
let agent = Agent(
  program: "/bin/sh", words: ["{prompt}"], copied: [], environment: [:], marks: [],
  planPrompt: "/p",
  rangePrompt: "/r", quotaSpent: "QUOTA SPENT", notSignedIn: nil, needsHosts: [], tell: ["true"])
let reviewer = Reviewer(
  name: "fake", model: "a-model", atOnce: 1, rangeCommits: rangeCommitsBound, madeBy: .agent(agent))
if place == "asks-docker" {
  // for its cgroup driver, as a run does before it makes its container, but gives it the seconds of the word after
  let word = CommandLine.arguments.dropFirst(2).first ?? ""
  print(
    exitOnError {
      guard let seconds = Int(word) else { throw Refused("\(word) is no number of seconds") }
      return try dockersCgroupDriver(stoppingAfter: .seconds(seconds))
    })
  exit(0)
}
if place == "unattended" {
  // one-gate test --all --note --unattended of the folder's checkout, each run of whose gate is this program's `test`
  exit(
    runUnattended(
      ["--all", "--note", Run.unattended], in: FileManager.default.currentDirectoryPath,
      home: NSHomeDirectory(), program: CommandLine.arguments[0], say: say))
}
if place == "as-one-gate" || place == "memory-of-one-gate" {
  // the words after it as one-gate runs them, whose passes are of this program: so one in a container's place is of the
  // program that "test" began it by; and, asked for its memory, the most this process has held, in bytes, as the last
  // line
  let ended = oneGate(
    Array(CommandLine.arguments.dropFirst(2)), in: FileManager.default.currentDirectoryPath,
    home: NSHomeDirectory())
  if place == "memory-of-one-gate" { print("held at most \(mostMemoryHeld())") }
  exit(ended)
}
if place == "whole-run-in-a-container" || place == "test" {
  // of the folder's checkout, by the docker the PATH holds: each try of "unattended" too, by the words it is given
  let ran = exitOnError {
    let asked =
      place == "test"
      ? try Run.asked(by: Array(CommandLine.arguments.dropFirst(2))) : Asked(run: .all)
    let folder = FileManager.default.currentDirectoryPath
    // as one-gate test does before it begins a container
    try LooksWithNoTool(
      repository: folder, systems: [.linux], parts: [], areOfAWholeRun: true,
      privateRepositories: { [] }, say: say
    ).make(.containerFile)
    return try runInAContainer(
      repository: Repository(holding: folder), names: ["src"],
      secondTry: try SecondTry.ofThisRun(asked), program: { "/bin/sh" }, say: say)
  }
  exit(ran.status)
}
if place == "review" {
  // of nothing, in a review's folder of the home, by the systemd-run and the systemctl the PATH holds, with the
  // most memory by then
  exit(
    saidWhenSignalled {
      let answered = exitOnError {
        try withAReviewsFolder(home: NSHomeDirectory(), say: say) { folder in
          let answer = try runReviewer(
            reviewer.name, as: agent, prompt: "", shown: [], closed: nil, mounts: [], workdir: "/",
            pointsAre: .files, bound: 900,
            home: NSHomeDirectory(), folder: folder, say: say)
          say(.passed("the reviewer answered"))
          return answer
        }
      }
      // before the end, after which stands what is kept and no more
      say(.passed("held at most \(mostMemoryHeld())"))
      // at once, as what a signal's last line stands after
      say(.passed("ended: \(answered.end)"))
      say(.passed("kept: \(answered.kept)"))
      return 0
    })
}
if place == "reviews-waiting" {
  // one-gate review waiting for the clones of the folder given, each review ended after so many seconds, one that a command is
  // given too, and the clones looked at again after so many; what an error ended before a reviewer was started waits for so
  // many too, where a third is given, what a command gave no end of, where a fourth is, the seconds that a command has
  // beside the review's own, 0 where no fifth is, and those that a reviewer of a spent quota rests, where a sixth is
  let words = Array(CommandLine.arguments.dropFirst(2))
  exit(
    saidWhenSignalled {
      exitOnError {
        guard (3...7).contains(words.count), let bound = Int(words[1]), let next = Int(words[2])
        else {
          throw Refused(
            "reviews-waiting takes <folder of clones> <seconds> <seconds> [<seconds> [<seconds> [<seconds> [<seconds>]]]]"
          )
        }
        var times = TimesOfARun(
          ofAPlan: bound, ofARange: bound, aroundAGivenReview: 0, untilTheNextLook: next)
        let rests = try words.dropFirst(3).map {
          guard let rest = TimeInterval($0) else { throw Refused("\($0) is no seconds") }
          return rest
        }
        if let rest = rests.first { times.afterAnError.ofNoReview = rest }
        if rests.count > 1 { times.afterAnError.ofNoEnd = rests[1] }
        if rests.count > 2 { times.aroundAGivenReview = Int(rests[2]) }
        if rests.count > 3 { times.afterAnError.ofASpentQuota = rests[3] }
        try reviewWaiting(
          [words[0]], from: words[0], home: NSHomeDirectory(), times: times, say: say)
      }
      return 0
    })
}
if place == "range-with-a-bound" {
  // the range named, or the next one, due or not, reviewed by the first reviewer of the machine's file in the folder's
  // checkout, ended after so many seconds: it ends as one-gate review one does
  let words = Array(CommandLine.arguments.dropFirst(2))
  exit(
    saidWhenSignalled {
      exitOnError {
        guard let bound = words.first.flatMap({ Int($0) }), words.count <= 2 else {
          throw Refused("range-with-a-bound takes <seconds> [<A>[,<A>…]..<B>]")
        }
        let machine = try ReviewMachineFile(home: NSHomeDirectory())
        let reviewer = try machine.givenReviewers()[0]
        var asked = RangeAsked.next(dueAt: nil)
        if words.count == 2 {
          let named = try NamedReview(["--reviewer", reviewer.name, "range", words[1]])
          if case .range(let range) = named.kind { asked = .named(range) }
        }
        let had = try turnHad(
          .range(asked, for: .linux, findings: machine.findingsOrigin(), startsAReviewer: true),
          of: FileManager.default.currentDirectoryPath, by: reviewer, among: machine.reviewers,
          shown: machine.shown,
          home: NSHomeDirectory(), times: TimesOfARun(ofARange: bound), say: say)
        if let why = had?.failure { say(.failed(why)) }
        return EndOfOneReview(had?.end).status
      }
    })
}
if place == "review-of-a-branch" {
  // one-gate review branch in the folder's checkout, with the seconds after which a command that started nothing is asked
  // again, those that a review has, and those for which fetches of no known cause are tried, 0 for its own
  let words = Array(CommandLine.arguments.dropFirst(2))
  exit(
    saidWhenSignalled {
      guard words.count >= 3, let next = Int(words[0]), let bound = Int(words[1]),
        let fetches = Int(words[2])
      else {
        say(
          .failed(
            "review-of-a-branch takes <seconds> <seconds> <seconds> <branch> [--reviewer <name>]"))
        return 1
      }
      var times = TimesOfARun(untilABranchIsAskedAgain: next)
      if bound > 0 { times.ofARange = bound }
      if fetches > 0 { times.ofFetchesOfNoKnownCause = fetches }
      return reviewABranch(
        Array(words.dropFirst(3)), in: FileManager.default.currentDirectoryPath,
        home: NSHomeDirectory(), times: times, say: { say($0) })
    })
}
if place == "passed-on" {
  // what a program prints, asked to end after so many seconds and killed so many later: how many lines and bytes came, how it
  // ended, and the most memory this process has held by then
  exit(
    saidWhenSignalled {
      let words = Array(CommandLine.arguments.dropFirst(2))
      var (lines, bytes) = (0, 0)
      let end = exitOnError {
        guard words.count > 2, let bound = Int(words[0]), let grace = Int(words[1]) else {
          throw Refused("passed-on takes <seconds> <seconds> <program> [<word>]…")
        }
        return try passingOn(
          whatIsPrintedBy: Array(words.dropFirst(2)), in: "/", stoppingAfter: .seconds(bound),
          endingWithin: .seconds(grace), begun: {},
          take: {
            lines += 1
            bytes += $0.utf8.count
          })
      }
      print("\(end): \(lines) lines of \(bytes) bytes, held at most \(mostMemoryHeld())")
      return 0
    })
}
if place == "past-its-bound-once-it-has-ended" {
  // the refusal of a program that printed more than is read and has ended by itself before this process looks at how much that is,
  // and the end that is known of it: the program holds this process (SIGSTOP) before it prints, and leaves one that lets this
  // process go on once the program has ended. A stopped process is shown as `t` by ps where it is traced, and as `T` else
  let script = """
    notSeen=$1
    # waits until ps shows the process $1, or "gone" where it shows none, in a state that the pattern $2 matches; past its
    # bound it writes each state that was seen into $notSeen, as the output has a bound, and lets this process go on
    wait_for() {
      bound=600
      last=$(($(date +%s) + bound)) seen=
      while :; do
        state=$(ps -o stat= -p $1)
        case ${state:-gone} in $2) return;; esac
        case " $seen " in *" ${state:-gone} "*) ;; *) seen="$seen ${state:-gone}";; esac
        [ $(date +%s) -lt $last ] || break
        sleep 0.01
      done
      echo "the process $1 was not seen as $2 in $bound s, but as:$seen" >"$notSeen"
      kill -CONT $PPID
      return 1
    }
    { wait_for $$ '[Zg]*' && kill -CONT $PPID; } >/dev/null &
    kill -STOP $PPID
    wait_for $PPID '[Tt]*' || exit 1
    echo 12345
    """
  let notSeen = FileManager.default.temporaryDirectory.appending(path: "not-seen-\(getpid())").path
  do {
    let ran = try attemptInOneLog(["sh", "-c", script, "sh", notSeen], outputUpTo: 4)
    print("not refused: \(ran)")
  } catch {
    let end = howTheProgramEnded(whichGaveNoAnswerFor: error)
    print("\(error)\nthe end that is known: \(end.map { "\($0)" } ?? "none")")
  }
  // after all else, so that the test which asks for the end above fails and shows it
  if FileManager.default.fileExists(atPath: notSeen) {
    print(exitOnError { try String(contentsOfFile: notSeen, encoding: .utf8) })
    exitOnError { try FileManager.default.removeItem(atPath: notSeen) }
  }
  exit(0)
}
#if os(Linux)
  /// Has each start by this thread refused though its program ran, where this process has the score of `takeAScoreThatAStartRaises()` as it
  /// begins: each write of four bytes, as ProcessRunner's that sets the score back to "500\n", fails, but one to the output or the errors.
  /// The filter of the system's calls that does so stays with the programs that are started.
  func haveTheScoreOfThisProcessNotSetBack() throws {
    #if arch(x86_64)
      let numberOfWrite: UInt32 = 1
    #else
      let numberOfWrite: UInt32 = 64
    #endif
    // code, where to go on by yes and by no, counted from the next, and the number that is meant
    typealias Instruction = (code: UInt16, yes: UInt8, no: UInt8, number: UInt32)
    let (load, isEqual, isGreater, end): (UInt16, UInt16, UInt16, UInt16) = (0x20, 0x15, 0x25, 0x06)
    let filter: [Instruction] = [
      (load, 0, 0, 0),  // the call's number
      (isEqual, 0, 5, numberOfWrite),
      (load, 0, 0, 32),  // its third argument, how many bytes
      (isEqual, 0, 3, 4),
      (load, 0, 0, 16),  // its first, the descriptor
      (isGreater, 0, 1, 2),
      (end, 0, 0, 0x0005_0000 | UInt32(EACCES)),
      (end, 0, 0, 0x7fff_0000),  // allowed
    ]
    // of a variable number of arguments in C, so Swift has no such function
    typealias Prctl = @convention(c) (Int32, UInt, UInt, UInt, UInt) -> Int32
    guard let found = unsafe dlsym(nil, "prctl") else { throw Refused("there is no prctl") }
    let prctl = unsafe unsafeBitCast(found, to: Prctl.self)
    let (noNewRights, setsAFilter): (Int32, Int32) = (38, 22)
    let isSet = filter.withUnsafeBufferPointer { instructions in
      let its: (UInt16, UnsafeRawPointer?) = unsafe (
        UInt16(instructions.count), UnsafeRawPointer(instructions.baseAddress)
      )
      return withUnsafePointer(to: its) { program in
        prctl(noNewRights, 1, 0, 0, 0) == 0
          && prctl(setsAFilter, 2, UInt(bitPattern: program), 0, 0) == 0
      }
    }
    guard isSet else { throw Refused("no filter of the system's calls is set: \(systemsWords())") }
  }
  /// Gives this process the score of 500 by which the kernel chooses what it kills out of memory. It is called before each start that is to
  /// be refused: a refused one leaves the higher score that it gave this process, and a start raises none that is as high already.
  func takeAScoreThatAStartRaises() throws {
    try Data("500".utf8).write(to: URL(fileURLWithPath: "/proc/self/oom_score_adj"))
  }
  if place == "starts-refused-once-the-program-runs" {
    // what is known of a message whose program is started so, and whether the program of a review that is given out counts as begun
    exitOnError {
      try haveTheScoreOfThisProcessNotSetBack()
      try takeAScoreThatAStartRaises()
    }
    let words = ["sleep", "900"]
    print("told: \(ToldASession(by: words, stoppingAfter: programTimeBound))")
    exitOnError { try takeAScoreThatAStartRaises() }
    var hasBegun = false
    do {
      let end = try passingOn(
        whatIsPrintedBy: words, in: "/", stoppingAfter: programTimeBound,
        endingWithin: .seconds(1), begun: { hasBegun = true }, take: { _ in })
      print("passed on: \(end)")
    } catch { print("passed on: \(hasBegun ? "had begun" : "had not begun"): \(error)") }
    exit(0)
  }
#endif
if place == "review-noted" {
  // on HEAD of the folder's checkout
  exit(
    saidWhenSignalled {
      _ = exitOnError {
        try appendNote(
          ["fake a-model plan 0"], on: "HEAD", of: reviewer,
          in: FileManager.default.currentDirectoryPath, again: "it", answer: nil,
          say: say)
      }
      return 0
    })
}
if place == "commits-said" {
  // from the commit given to itself, in the folder's checkout
  let commit = CommandLine.arguments.dropFirst(2).first ?? ""
  exit(
    saidWhenSignalled {
      print(
        commitsSaid(
          since: commit, to: commit, in: FileManager.default.currentDirectoryPath, none: "none"))
      return 0
    })
}
if place == "stops-what-ended-reviews-left" {
  exitOnError { try removeWhatEndedReviewsLeft(home: NSHomeDirectory(), say: say) }
  exit(0)
}
if place == "deletes-what-ended-runs-left" || place == "deletes-what-ended-reviews-left" {
  // under the home, a signal coming as the first is told of, and then goes on with its work, which starts a program after
  // what starts none
  reportSignalsByTheGate()
  exitOnError { try handleSignals() }
  func sayAndSignal(_ line: Line) {
    say(line)
    kill(getpid(), SIGTERM)
  }
  exitOnError {
    if place == "deletes-what-ended-runs-left" {
      try removeWhatEndedRunsLeft(say: sayAndSignal)
    } else {
      try removeFoldersOfEndedReviews(home: NSHomeDirectory(), say: sayAndSignal)
    }
    say(.passed("began the work"))
    try run(["echo", "went on"], output: .ofThisProcess, errors: .ofThisProcess)
  }
  exit(0)
}
if place == "deletes-folders-of-ended-runs" {
  // a signal comes as the first removal is told of
  reportSignalsByTheGate()
  exitOnError { try handleSignals() }
  exitOnError {
    let status = try inAFolderOfTheRun(
      say: {
        say(.failed($0))
        // a second would end the process at once
        if interruptingSignal == nil { kill(getpid(), SIGTERM) }
      },
      {
        say(.passed("began the work"))
        return 0
      })
    exit(status)
  }
}
if place == "lists-a-folder" {
  // whether the system lets this program list the folder named: "listed" or "refused", and any other failure ends it with 1
  exitOnError {
    do {
      _ = try FileManager.default.contentsOfDirectory(atPath: CommandLine.arguments[2])
      print("listed")
    } catch CocoaError.fileReadNoPermission { print("refused") }
  }
  exit(0)
}
#if os(macOS)
  if place == "says-the-systems-folders" {
    // the last first, as Foundation may ask for the temporary one, and the system writes what it answers into TMPDIR
    for name in [_CS_DARWIN_USER_CACHE_DIR, _CS_DARWIN_USER_TEMP_DIR] {
      var path = [CChar](repeating: 0, count: Int(PATH_MAX))
      let bytes = unsafe confstr(name, &path, path.count)
      print(bytes > 0 ? text(ofName: Array(path.prefix(bytes))) : "none")
    }
    print(NSTemporaryDirectory())
    print(environmentOfTheGate["TMPDIR"] ?? "none")
    exit(0)
  }
  if place == "answers-for-itself" {
    // becomes the program that the words after it name by its path, for which macOS then goes by that program's own rights
    // and not by those of what started the tests. No header has the call that asks for it.
    typealias Disclaim = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32
    guard CommandLine.arguments.count > 2,
      let disclaim = unsafe dlsym(
        UnsafeMutableRawPointer(bitPattern: -2), "responsibility_spawnattrs_setdisclaim")
    else { fatalError("no program is named, or macOS has no call by which one answers for itself") }
    var attributes: posix_spawnattr_t?
    unsafe posix_spawnattr_init(&attributes)
    unsafe posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETEXEC))
    let refused = unsafe unsafeBitCast(disclaim, to: Disclaim.self)(&attributes, 1)
    let code = unsafe posix_spawn(
      nil, CommandLine.arguments[2], nil, &attributes, CommandLine.unsafeArgv + 2, environ)
    fatalError(
      "\(CommandLine.arguments[2]) did not begin: \(refused), \(code) (\(systemsWords(of: code)))")
  }
#endif
if place == "says" {
  let part = Part("said", kinds: [.run], tools: []) { (steps) throws(PartStopped) in
    try steps.check("passes") {}
    try steps.step("fails", of: [.run], with: []) { throw Refused("planted") }
  }
  exit(runGate([part], repository: FileManager.default.currentDirectoryPath, run: .all))
}
/// What a signal's lines are read of: a step that waits for a program, sent the signal by its name, or by the gate itself.
if place == "memory-of-private-names" {
  // one-gate private-names with the words after, how many bytes it printed of a text, and the most
  // memory
  var printed = 0
  let status = privateNamesMain(
    Array(CommandLine.arguments.dropFirst(2)), say: say, print: { printed = $0.utf8.count })
  print("ended with \(status) after \(printed) bytes\nheld at most \(mostMemoryHeld())")
  exit(0)
}
if place == "reader-gone" {
  // a gate of a step whose program ignores SIGPIPE and writes the file given as it is asked to end, and which writes a
  // line once that program runs, whose reader is gone; its own lines are kept from there, as the first would end it sooner
  let cleaned = CommandLine.arguments.dropFirst(2).first ?? ""
  let part = Part("held", kinds: [.run], tools: []) { (steps) throws(PartStopped) in
    try steps.step("waits", of: [.run], with: []) {
      let script = """
        trap '' PIPE
        trap ': >"$1"; exit' TERM
        : >"$1.ready"
        while :; do sleep 0.05 & wait $!; done
        """
      let running = try Running(
        ["sh", "-c", script, "sh", cleaned], output: .ofThisProcess, errors: .ofThisProcess)
      while !FileManager.default.fileExists(atPath: "\(cleaned).ready") { usleep(10_000) }
      say(.passed("a line"))
      _ = try running.wait()
    }
  }
  let repository = FileManager.default.currentDirectoryPath
  exit(saidWhenSignalled { runGate([part], repository: repository, run: .all) { _ in } })
}
if place == "ended-by" {
  let by = CommandLine.arguments.dropFirst(2).first ?? ""
  let part = Part("held", kinds: [.run], tools: []) { (steps) throws(PartStopped) in
    let folder = try steps.folder
    print("folder \(folder)")
    try steps.step("first", of: [.run], with: [], reads: ["a"]) {}
    try steps.step("waits", of: [.run], with: []) {
      switch by {
      case "itself":
        try run(["true"], output: .ofThisProcess, errors: .ofThisProcess)
        kill(getpid(), SIGTERM)
      case "told":
        let script = #"echo "a program is given ${ONE_GATE_PLACE:-no place}"; kill -TERM $PPID"#
        try run(["sh", "-c", script], output: .ofThisProcess, errors: .ofThisProcess)
      case "twice":
        try run(
          ["sh", "-c", "trap '' INT; kill -INT $PPID; sleep 0.3; kill -TERM $PPID; sleep 900"],
          output: .ofThisProcess, errors: .ofThisProcess)
      default:
        // a shell may start a program in the moment it holds a signal back, which that program then never gets
        try run(
          ["sh", "-c", "kill -\(by) $PPID; while :; do :; done"], output: .ofThisProcess,
          errors: .ofThisProcess)
      }
    }
  }
  let repository = FileManager.default.currentDirectoryPath
  exit(saidWhenSignalled { runGate([part], repository: repository, run: .all) })
}
let forwarded = CommandLine.arguments.dropFirst(2).first ?? "/dev/null"
func program(asks: Bool) -> [String] {
  let script = """
    trap 'echo forwarded > "$1"; exit 1' INT
    : > "$1.ready"
    \(asks ? "kill -INT $PPID" : "")
    i=0; while [ $i -lt 18000 ]; do sleep 0.05; i=$((i + 1)); done
    """
  return ["sh", "-c", script, "sh", forwarded]
}
let part = Part("held", kinds: [.run], tools: []) { (steps) throws(PartStopped) in
  defer {
    // to this process's own output, as a test holds what comes first there
    _ = try? Running(
      ["echo", "cleaned up"], output: .ofThisProcess, errors: .ofThisProcess,
      atASignal: .runsAsCleanup
    ).wait(stoppingAfter: .seconds(600))
  }
  if place == "step" {
    try steps.step("waits", of: [.run], with: []) {
      try run(program(asks: true), output: .ofThisProcess, errors: .ofThisProcess)
    }
    try steps.step("after", of: [.run], with: []) { print("after ran") }
  } else if place == "before-wait-ignored" {
    try steps.step("waits", of: [.run], with: []) {
      let running = try Running(
        [
          "sh", "-c", #"trap '' INT; : > "$1.ready"; sleep 900; echo "ended by itself""#, "sh",
          forwarded,
        ], output: .ofThisProcess, errors: .ofThisProcess)
      while !FileManager.default.fileExists(atPath: forwarded + ".ready") { usleep(10_000) }
      raise(SIGINT)
      _ = try running.wait()
    }
    try steps.step("after", of: [.run], with: []) { print("after ran") }
  } else if place == "before-wait" {
    try steps.step("waits", of: [.run], with: []) {
      let running = try Running(
        program(asks: false), output: .ofThisProcess, errors: .ofThisProcess)
      // once the shell's trap is set
      while !FileManager.default.fileExists(atPath: forwarded + ".ready") { usleep(10_000) }
      raise(SIGINT)
      _ = try running.wait()
    }
    try steps.step("after", of: [.run], with: []) { print("after ran") }
  } else if place == "group" {
    let late = """
      sh -c ': > "$1.ready"; while kill -0 "$2" 2>/dev/null; do sleep 0.05; done; sleep 0.5; echo late > "$1"' \
        sh "$1" $$ &
      # once that process runs, with SIGINT ignored as a background one is
      while [ ! -e "$1.ready" ]; do sleep 0.01; done
      kill -INT $PPID
      wait
      """
    try steps.step("waits", of: [.run], with: []) {
      try run(["sh", "-c", late, "sh", forwarded], output: .ofThisProcess, errors: .ofThisProcess)
    }
  } else if place == "wait-up-to" {
    try steps.step("waits", of: [.run], with: []) {
      // the program asks the gate to end once the gate says it is about to wait; one sent before the wait began would
      // be no wait's to refuse
      let script = """
        trap 'echo forwarded > "$1"; exit 1' INT
        while [ ! -e "$1.waiting" ]; do sleep 0.01; done
        kill -INT $PPID
        i=0; while [ $i -lt 18000 ]; do sleep 0.05; i=$((i + 1)); done
        """
      let running = try Running(
        ["sh", "-c", script, "sh", forwarded], output: .ofThisProcess, errors: .ofThisProcess)
      try Data().write(to: URL(fileURLWithPath: forwarded + ".waiting"))
      _ = try running.wait(upTo: .seconds(900))
      print("wait returned")
    }
    try steps.step("after", of: [.run], with: []) { print("after ran") }
  } else if place == "twice" {
    let script = """
      # the second once the gate has passed the first on, as two of one kind that wait are given as one; each sleep is
      # waited for by wait, which a signal ends, as a shell may drop one that comes while it runs a program
      trap ': >"$1.passed"' INT
      echo $$ > "$1"
      kill -INT $PPID
      n=0
      until [ -e "$1.passed" ]; do n=$((n + 1)); [ $n -lt 6000 ] || exit 3; sleep 0.05 & wait $!; done
      trap '' INT
      kill -INT $PPID
      sleep 900
      """
    try steps.step("waits", of: [.run], with: []) {
      // its seconds to end by itself are as many, so a gate that waits them out is told from one that ends at once
      _ = try Running(
        starting: ["sh", "-c", script, "sh", forwarded], output: .ofThisProcess,
        errors: .ofThisProcess, endingWithin: .seconds(900)
      ).wait()
    }
  } else if place == "in-process" {
    try steps.step("raises", of: [.run], with: []) { raise(SIGINT) }
    try steps.step("after", of: [.run], with: []) { print("after ran") }
  } else if place == "check-in-process" {
    try steps.check("raises") { raise(SIGINT) }
    try steps.check("after") { print("after ran") }
  } else if place == "defer" {
    defer { raise(SIGINT) }
    try steps.step("first", of: [.run], with: []) {}
  } else if place == "between" {
    raise(SIGINT)
    try steps.check("after") { print("after ran") }
  } else if place == "between-step" {
    raise(SIGINT)
    try steps.step("after", of: [.run], with: []) { print("after ran") }
  } else if place == "folder" || place == "folder-locked" {
    let folder = try steps.folder
    print("folder \(folder)")
    try steps.step("raises", of: [.run], with: []) {
      if place == "folder-locked" {
        try FileManager.default.createDirectory(
          atPath: "\(folder)/locked/inside", withIntermediateDirectories: true)
        try FileManager.default.setAttributes(
          [.posixPermissions: 0o555], ofItemAtPath: "\(folder)/locked")
      }
      raise(SIGINT)
    }
  } else if place == "passes" {
    try steps.step("first", of: [.run], with: []) {}
  } else {
    try steps.step("first", of: [.run], with: []) {}
    try steps.check("signals") {
      try run(["sh", "-c", "kill -INT $PPID"], output: .ofThisProcess, errors: .ofThisProcess)
    }
  }
}
let next = Part("next", kinds: [.run], tools: []) { _ in print("after ran") }
let status = runGate(
  [part, next], repository: FileManager.default.currentDirectoryPath, run: .all
) { print($0) }
print("runGate answered \(status)")
exit(status)
