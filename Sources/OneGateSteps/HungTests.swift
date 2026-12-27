import Foundation

/// What stands in each line that tells how a program stood as it hung, by which `why` shows it.
let asItHung = "as it hung"

/// How long Swift's own backtrace of a test process is waited for, which reads the debug information of all it is
/// built of.
private let secondsForTheStacks = 60

/// Ends a program that hangs, having looked at it, as nothing is left to ask afterwards: `output` is the file it prints
/// to, open for reading since its start, and answered are what it printed and what is said of how it stood, "" where
/// nothing is, and how the program was stopped, with what may still run.
typealias EndOfOneThatHangs = (_ program: consuming Running, _ output: FileHandle) throws -> (
  text: String, seen: String, stop: Stop
)

/// Ends `program`, a `swift test` that hangs, and tells the threads of its test processes by the frames that stand in
/// files of `root`, with the file that keeps them whole. On Linux each process in its turn is sent SIGQUIT, by which Swift
/// prints every thread's stack among the tests' own lines and goes on: `text` is what the run printed before the stacks and after
/// them. On macOS, where Swift prints none unless its process was started to, `sample` reads them. A test that is
/// suspended stands on no thread. Where the system's processes cannot be read, no stack is, and `seen` says why.
func endOfHungSwiftTests(
  _ program: consuming Running, printingTo output: FileHandle, root: String
) throws -> (text: String, seen: String, stop: Stop) {
  var tests: [Int32] = []
  var notNamed: ProcessesNotNamed?
  var notTold = ""
  do {
    for process in try program.processes() {
      switch programOf(process) {
      case .named(let name) where isATestsProgram(name): tests.append(process)
      case .named, .gone: break
      case .notRead(let why):
        // the others' stacks are read all the same, as this may be no test's
        notTold +=
          "\nno stack of the process \(process) was read, as which program it runs is not known: \(why)"
      }
    }
  } catch let refused as Refused {
    try refuseIfInterrupted()
    notNamed = ProcessesNotNamed(refused)
  }
  guard !tests.isEmpty || notNamed != nil else {
    let stop = try program.stop()
    return (
      try trimmedText(of: output),
      "no process of its tests was running \(asItHung), so no stack was read: what ran then was swift test before them, "
        + "as where it waits for another run that holds the package's build folder, or the program it is run under\(notTold)",
      stop
    )
  }
  #if os(Linux)
    let askedAt = Int(try output.seekToEnd())
    let turns = try askForTheStacks(of: tests, in: program, printingTo: output, askedAt: askedAt)
  #else
    let seen = tests.isEmpty ? "" : stacksReadBySample(of: tests, root: root)
  #endif
  // the tests' processes alone, as a program it is run under may have started swift test in a group of its own
  let stop = try program.stopAfterWhatItStarted {
    if case .named(let name) = programOf($0) { isATestsProgram(name) } else { false }
  }
  if let notNamed {
    return (
      try trimmedText(of: output),
      "no stack was read \(asItHung), as \(notNamed.reason(beside: stop))" + notTold, stop
    )
  }
  #if os(Linux)
    try output.seek(toOffset: 0)
    let printed = StacksAmongTheOutput(
      of: try output.readToEnd() ?? Data(), askedAt: askedAt, processes: turns.asked)
    guard let stacks = printed.stacks else {
      return (
        printed.text,
        "no stack was printed \(asItHung): Swift prints those of a process sent SIGQUIT unless SWIFT_BACKTRACE turns "
          + "it off" + turns.saidOfTheLookNotRead(beside: stop) + turns.saidOfThoseNotAsked
          + notTold, stop
      )
    }
    let threads = framesByThread(printedBySwift: stacks, root: root)
    return (
      printed.text,
      said(of: stacks, threads: threads)
        + (printed.areWhole
          ? ""
          : "\nthe end of those stacks was not printed" + turns.saidOfTheLookNotRead(beside: stop))
        + turns.saidOfThoseNotAsked + notTold, stop
    )
  #else
    return (try trimmedText(of: output), seen + notTold, stop)
  #endif
}

/// That the processes of a program that hung could not be named, by what `Running.processes()` threw.
struct ProcessesNotNamed: Equatable {
  /// The refusal's own words.
  let said: String
  /// Nil where the refusal is for another cause than that the system's processes could not be read.
  let cause: MayStillRun.NotKnown?

  /// Why that was, beside `stop`, the end of the same program. Where the processes could not be read as it was ended either, for the
  /// same cause, `stop` says that cause and its mend in the same text, and this says that alone.
  func reason(beside stop: Stop) -> String {
    guard let cause, cause == stop.mayStillRun?.notKnown else { return said }
    return
      "the system's processes could not be read, for the cause told below with what may still run"
  }
}

extension ProcessesNotNamed {
  init(_ refused: Refused) {
    self.init(said: "\(refused)", cause: refused.whyItsProcessesCannotBeNamed)
  }
}

/// What Swift prints last of a process that was sent SIGQUIT, with the seconds after it.
private let endOfStacks = Data("\nBacktrace took ".utf8)

/// What Swift printed of the threads of processes that were sent SIGQUIT, apart from what the tests and `swift test`
/// printed before it and after it, as how each test ended.
struct StacksAmongTheOutput {
  /// All that was printed but `stacks`.
  let text: String
  /// Nil where none was printed.
  let stacks: String?
  /// Whether each that was begun has its end.
  let areWhole: Bool

  /// `askedAt` is how many bytes `output` had when `processes` of them were asked. Swift names no process in what it
  /// prints, and a test may print the same, as one that tests a program which does: so what stands before that place is a
  /// test's, and of what follows the last ones are taken, as many as were asked. One begins at the last line of its
  /// beginning before its end, as a test may print that line alone.
  init(of output: Data, askedAt: Int, processes: Int) {
    let beginning = Data("*** Signal \(SIGQUIT): Backtracing from".utf8)
    var whole: [Range<Int>] = []
    var left = min(askedAt, output.count)..<output.count
    while let found = output.range(of: endOfStacks, in: left) {
      let after = output[found.upperBound...].firstIndex(of: UInt8(ascii: "\n")).map { $0 + 1 }
      let next = after ?? output.count
      if let start = output.range(
        of: beginning, options: .backwards, in: left.lowerBound..<found.lowerBound)
      {
        whole.append(start.lowerBound..<next)
      }
      left = next..<output.count
    }
    var places = whole
    places.removeFirst(max(places.count - processes, 0))
    var begun: Int?
    for _ in places.count..<max(processes, places.count) {
      guard
        let start = output.range(
          of: beginning, options: .backwards, in: left.lowerBound..<(begun ?? left.upperBound))
      else { break }
      begun = start.lowerBound
    }
    if let begun { places.append(begun..<output.count) }

    var others = Data()
    var at = 0
    for place in places {
      others += output[at..<place.lowerBound]
      at = place.upperBound
    }
    text = trimmedText(of: others + output[at...])
    stacks =
      places.isEmpty
      ? nil : places.map { String(decoding: output[$0], as: UTF8.self) }.joined()
    areWhole = begun == nil
  }
}

/// Whether it is what SwiftPM starts to run a package's tests: a program of each target, one of them all by the native
/// build system, and on macOS a helper that loads them.
private func isATestsProgram(_ name: String) -> Bool {
  name.hasSuffix("-test-runner") || name.hasSuffix(".xctest") || name == "xctest"
    || name == "swiftpm-testing-helper"
}

/// The program that a process runs.
enum ProgramOfAProcess: Equatable {
  case named(String)
  /// The process has ended.
  case gone
  case notRead(why: String)
}

func programOf(_ process: Int32) -> ProgramOfAProcess {
  #if os(Linux)
    var bytes = [UInt8](repeating: 0, count: Int(PATH_MAX))
    let length = unsafe readlink("/proc/\(process)/exe", &bytes, bytes.count)
  #else
    var bytes = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
    let length = Int(unsafe proc_pidpath(process, &bytes, UInt32(bytes.count)))
  #endif
  guard length > 0 else {
    return [ENOENT, ESRCH].contains(errno) ? .gone : .notRead(why: systemsWords())
  }
  return .named(
    (String(decoding: bytes.prefix(length), as: UTF8.self) as NSString).lastPathComponent)
}

/// What a look tells while a process prints its stacks.
struct LookAtStacks {
  enum Printing {
    case goesOn
    case none
    case notKnown(ProcessesNotNamed)
  }

  /// How many stacks have their end printed, of all processes asked so far.
  let ends: Int
  let printing: Printing
}

/// How the processes of a run's tests were asked for their stacks.
struct TurnsOfStacks: Equatable {
  /// How many of them were.
  var asked = 0
  /// Those that were not, as the time for all was over.
  var notAsked: [Int32] = []
  /// Why the last look at one could not read the processes, so that its stacks may have been cut off; else nil.
  var notRead: ProcessesNotNamed?

  func saidOfTheLookNotRead(beside stop: Stop) -> String {
    notRead.map {
      "\nwhether they were still being printed is not known, as \($0.reason(beside: stop))"
    } ?? ""
  }

  var saidOfThoseNotAsked: String {
    notAsked.isEmpty
      ? ""
      : "\nnot asked for \(notAsked.count == 1 ? "its" : "their") stacks, as the \(secondsForTheStacks) s for those of all "
        + "were over with the ones before: process \(notAsked.map(String.init).joined(separator: ", "))"
  }
}

/// Asks each of `processes` for its stacks once the one before has printed its own, as all print into one file and Swift
/// names no process there: those of two at once would be mixed. The next one's turn comes too where nothing is seen of
/// the one before for as long as `silent`, as Swift may be told to print none; and none is asked once `all` is over, which
/// is the time of all of them. That one was silent, or its time is over, is said by a look alone that began after it and
/// saw nothing new: the system may hold this thread for longer than either while the process prints. `ask` answers whether
/// the process is there to be asked. Both times go by `clock`.
func askedInTurn(
  _ processes: [Int32], within all: Duration, silentFor silent: Duration, clock: ClockOfBounds,
  ask: (Int32) -> Bool, look: () throws -> LookAtStacks
) throws -> TurnsOfStacks {
  let began = clock()
  var turns = TurnsOfStacks()
  var ends = 0
  for (at, process) in processes.enumerated() {
    guard clock() - began < all else {
      turns.notAsked = Array(processes[at...])
      break
    }
    // one more than were seen, as a process before this one may have printed none
    let endsWanted = ends + 1
    guard ask(process) else { continue }
    turns.asked += 1
    // the program that prints them is started a moment after the signal, and that of a small one may be over between
    // two looks, so what it printed is looked at too
    var lastSeen = clock()
    var notRead: ProcessesNotNamed?
    looks: while true {
      let lookedAt = clock()
      let seen = try look()
      if seen.ends > ends { (ends, lastSeen) = (seen.ends, clock()) }
      switch seen.printing {
      case .goesOn: (notRead, lastSeen) = (nil, clock())
      case .none:
        notRead = nil
        if ends >= endsWanted { break looks }
      case .notKnown(let why):
        // looked for again, as they are printed all the same and the next look may read the processes
        notRead = why
      }
      if lookedAt - began >= all || lookedAt - lastSeen >= silent { break }
      usleep(20_000)
    }
    if let notRead { turns.notRead = notRead }
  }
  return turns
}

#if os(Linux)
  /// Each of `tests` has then printed its stacks to `output`, or had the seconds for it: `secondsForTheStacks` for all of
  /// them, and 2 from the last look that saw any of its own. A signal to this process ends it, as the gate that this one
  /// runs inside gives it less than these seconds (`timeAGateHasToEnd`).
  private func askForTheStacks(
    of tests: [Int32], in program: borrowing Running, printingTo output: FileHandle, askedAt: Int
  ) throws -> TurnsOfStacks {
    var ends = EndsOfStacks(in: output, from: askedAt)
    return try askedInTurn(
      tests, within: .seconds(secondsForTheStacks), silentFor: .seconds(2), clock: { .now },
      ask: { kill($0, SIGQUIT) == 0 },
      look: {
        try refuseIfInterrupted()
        try ends.look()
        do {
          let isPrinting = try program.processes().contains {
            // one whose program is not read is no backtracer, which runs as this user
            if case .named(let name) = programOf($0) {
              name.hasPrefix("swift-backtrace")
            } else {
              false
            }
          }
          return LookAtStacks(ends: ends.count, printing: isPrinting ? .goesOn : .none)
        } catch let refused as Refused {
          try refuseIfInterrupted()
          return LookAtStacks(ends: ends.count, printing: .notKnown(ProcessesNotNamed(refused)))
        }
      })
  }

  /// How many of Swift's backtraces have ended in what is printed from a place on, read as it grows.
  private struct EndsOfStacks {
    private(set) var count = 0
    private let output: FileHandle
    private var at: UInt64
    /// The last bytes read, in which an end may have begun.
    private var before = Data()

    init(in output: FileHandle, from place: Int) { (self.output, at) = (output, UInt64(place)) }

    mutating func look() throws {
      try output.seek(toOffset: at)
      while let new = try output.read(upToCount: bytesReadAtOnce), !new.isEmpty {
        at += UInt64(new.count)
        let held = before + new
        var left = held.startIndex..<held.endIndex
        while let end = held.range(of: endOfStacks, in: left) {
          count += 1
          left = end.upperBound..<held.endIndex
        }
        before = Data(held[left].suffix(endOfStacks.count - 1))
      }
    }
  }
#else
  private func stacksReadBySample(of tests: [Int32], root: String) -> String {
    do {
      return try inFolder { folder in
        try tests.map { process in
          let file = "\(folder)/\(process).sample"
          let (end, text) = try attemptInOneLog(
            ["sample", "\(process)", "1", "-file", file, "-fullPaths"],
            stoppingAfter: .seconds(secondsForAQuestion))
          guard end == .exited(0) else {
            return
              "no stack of the process \(process) was read \(asItHung), as sample ended with \(end.whatHappened)\(saidOfTheLoad(where: end)): \(text)"
          }
          let stacks: String
          do { stacks = String(decoding: try bytes(ofFile: file), as: UTF8.self) } catch {
            return "no stack of the process \(process) was read \(asItHung): \(error)"
          }
          return said(of: stacks, threads: framesByThread(readBySample: stacks, root: root))
        }.joined(separator: "\n")
      }
    } catch {
      return "no stack was read \(asItHung): \(error)"
    }
  }
#endif

/// A line for each place threads stood in, and one that names the file of every stack.
private func said(of stacks: String, threads: [[String]]) -> String {
  var times: [String: Int] = [:]
  var places: [String] = []
  for frames in threads where !frames.isEmpty {
    let place = frames.joined(separator: ", called by ")
    if times[place] == nil { places.append(place) }
    times[place, default: 0] += 1
  }
  let lines = places.map { place in
    let threads = times[place] ?? 1
    return "\(asItHung), \(threads == 1 ? "a thread" : "\(threads) threads") stood in \(place)"
  }
  let none =
    "\(asItHung), no thread stood in a file of the repository: a test that waits suspended stands on none"
  return
    ((lines.isEmpty ? [none] : lines) + ["the stacks of every thread \(asItHung): \(kept(stacks))"])
    .joined(separator: "\n")
}

/// The frames of each thread that Swift's backtrace says a file of `root` for, the innermost first, as
/// `waitForIt() (Sources/A/A.swift:2)`.
func framesByThread(printedBySwift stacks: String, root: String) -> [[String]] {
  let folders = foldersWritten(of: root)
  var threads: [[String]] = []
  for line in stacks.split(whereSeparator: \.isNewline) {
    if line.contains(/^Thread \d/) { threads.append([]) }
    // a closure's name holds an " in " of its own, and a program's may hold a space
    guard !threads.isEmpty,
      let (_, name, path, number) = line.firstMatch(
        of: /0x[0-9a-f]+ (.+) in .+? at (\/.+):(\d+):\d+/)?.output,
      let frame = frame(of: name.replacing(/\ \+ \d+$/, with: ""), at: path, number, in: folders)
    else { continue }
    threads[threads.count - 1].append(frame)
  }
  return threads
}

/// As the other, from macOS's `sample -fullPaths`, which looks at a thread many times and prints a tree of what it stood
/// in, from the outermost in, each with how many of the looks met it there: the way most of them met is taken, as a
/// thread that is busy goes by several.
func framesByThread(readBySample stacks: String, root: String) -> [[String]] {
  let folders = foldersWritten(of: root)
  var threads: [[(depth: Int, looks: Int, frame: Substring)]] = []
  for line in stacks.split(whereSeparator: \.isNewline) {
    // the sums over all threads follow, in the form of a frame
    if line.hasPrefix("Total number in stack") { break }
    guard let (_, before, looks, frame) = line.firstMatch(of: /^([ +!:|]*)(\d+) (.+)$/)?.output
    else { continue }
    if frame.hasPrefix("Thread_") {
      threads.append([])
    } else if !threads.isEmpty {
      threads[threads.count - 1].append((before.count, Int(looks) ?? 0, frame))
    }
  }
  return threads.map { thread in
    var way: [String] = []
    var rest = thread[...]
    while let depth = rest.first?.depth,
      let most = rest.indices.filter({ rest[$0].depth == depth }).max(by: {
        rest[$0].looks < rest[$1].looks
      })
    {
      if let (_, name, path, number) = rest[most].frame.firstMatch(
        of: /^(.+?)  \(in .+?\).*  (\/.+?):(\d+)[\d,.]*$/)?.output,
        let frame = frame(of: name, at: path, number, in: folders)
      {
        way.insert(frame, at: 0)
      }
      rest = rest[(most + 1)...].prefix { $0.depth > depth }
    }
    return way
  }
}

/// The beginnings of the paths of `root`'s files, as the compiler may have written them: by its own path, and by that with
/// the links in it followed, as macOS's /tmp is one to /private/tmp.
private func foldersWritten(of root: String) -> Set<String> {
  // where nothing stands at it, as a test's, no link of it is there to follow
  let real = (try? realPath(root)) ?? root
  return Set([root, real].map { $0.hasSuffix("/") ? $0 : "\($0)/" })
}

/// Nil where the file is none of those in `folders`: another package's or one that a macro wrote. A line of 0 is of code
/// the compiler put together from several.
private func frame(
  of name: Substring, at path: Substring, _ line: Substring, in folders: Set<String>
) -> String? {
  guard let folder = folders.first(where: path.hasPrefix) else { return nil }
  let file = path.dropFirst(folder.count)
  if file.contains(".build/") { return nil }
  return "\(name) (\(file)\(line == "0" ? "" : ":\(line)"))"
}
