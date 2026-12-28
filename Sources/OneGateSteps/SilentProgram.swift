import Foundation

/// The seconds for which the program of `one-gate simulator` may print nothing before it is ended as hung. xcodebuild
/// prints no line while one file compiles or one test runs, and nothing at all of a build it is given -quiet, so this is
/// longer than a whole build and far shorter than `programTimeBound`, which alone would end one that waits for ever.
package let secondsOfSilenceOnASimulator = 600

/// How long a program that is looked at has run, and printed nothing.
struct SilenceOfAProgram {
  private var began: ContinuousClock.Instant
  private var grew: ContinuousClock.Instant
  private var looked: ContinuousClock.Instant

  init(at start: ContinuousClock.Instant) { (began, grew, looked) = (start, start, start) }

  var ran: Duration { looked - began }
  var silent: Duration { looked - grew }

  /// A look at `now`, `printed` where it printed since the one before. Where it did not, and `waits` says that it waits
  /// for another's work, the time since that look counts for neither, and is answered.
  mutating func look(
    at now: ContinuousClock.Instant, printed: Bool, waits: () throws -> Bool
  ) rethrows -> Duration? {
    let since = now - looked
    looked = now
    if printed {
      grew = now
    } else if try waits() {
      (began, grew) = (began + since, now)
      return since
    }
    return nil
  }
}

/// The most often that those that wait are told of what a program prints, as each telling writes a file.
private let secondsBetweenTellings = 10

/// Tells those that wait for the lock at `lock` how long the program that its holder runs has printed nothing: from its
/// start, then of each line within `secondsBetweenTellings`, counted by the clock that the bounds of that program go by.
struct SilenceToldToThoseThatWait {
  private let lock: String
  private var printed = Date()
  private var told: Date
  private var toldAt: ContinuousClock.Instant

  /// Made before the program is started, at `now`.
  init(under lock: String, at now: ContinuousClock.Instant) {
    self.lock = lock
    toldAt = now
    told = printed
    tellThoseThatWait(printedAt: printed, under: lock)
  }

  /// A look at `now`, `didPrint` where the program printed since the one before.
  mutating func look(at now: ContinuousClock.Instant, printed didPrint: Bool) {
    if didPrint { printed = Date() }
    guard printed != told, now - toldAt >= .seconds(secondsBetweenTellings) else {
      return
    }
    (told, toldAt) = (printed, now)
    tellThoseThatWait(printedAt: printed, under: lock)
  }

  /// Once the program has ended.
  func end() { tellThoseThatWait(printedAt: nil, under: lock) }
}

/// A file that a program writes, passed on as it grows to a stream of this process's, in pieces.
private struct PassedOnAsItGrows {
  let file: FileHandle
  private let program: String
  private let stream: Int32
  /// As a person is told it: standard output, standard error, or both where they are one file.
  private let streamsName: String
  private var passed: UInt64 = 0

  init(_ path: String, of program: String, to stream: Int32, named streamsName: String) throws {
    file = try fileHandle(toRead: path)
    (self.program, self.stream, self.streamsName) = (program, stream, streamsName)
  }

  /// Whether it had grown.
  mutating func passOn() throws -> Bool {
    let before = passed
    try file.seek(toOffset: passed)
    while let piece = try file.read(upToCount: bytesReadAtOnce), !piece.isEmpty {
      // a reader that is gone ends the run by its SIGPIPE
      if let error = errorOfWriting(Array(piece), to: stream), error != EPIPE {
        throw Refused(
          "what \(program) printed on its \(streamsName) could not be written to this command's \(streamsName): "
            + "\(systemsWords(of: error)): mend what holds this command's \(streamsName) (df says whether its disk is "
            + "full) and run the command again")
      }
      passed += UInt64(piece.count)
    }
    return passed != before
  }
}

private func isOneFile(_ one: Int32, _ other: Int32) -> Bool {
  var first = stat()
  var second = stat()
  return unsafe fstat(one, &first) == 0 && fstat(other, &second) == 0
    && first.st_dev == second.st_dev && first.st_ino == second.st_ino
}

/// How the program ended whose output is this command's, waited for in looks: one that has printed nothing for
/// `secondsOfSilenceOnASimulator` is ended as hung, with the stacks of the apps in the simulator `udid`, and refused; one
/// that has run for `programTimeBound` is ended too. So it writes into files, which are passed on as they grow. Both
/// bounds go by `clock`.
func endOfWatched(
  _ words: [String], environment: [String: String], on udid: String, turn: String,
  clock: ClockOfBounds
) throws -> End {
  try inFolder { folder in
    let printedToOutput = "\(folder)/printed-to-standard-output"
    // one file where both streams are one here, by which their lines keep their order
    let areOne = isOneFile(STDOUT_FILENO, STDERR_FILENO)
    let printedToErrors = areOne ? printedToOutput : "\(folder)/printed-to-standard-error"
    var toTheLine = SilenceToldToThoseThatWait(under: turn, at: clock())
    defer { toTheLine.end() }
    var program = try Running(
      words, environment: .ofThisProcess(adding: environment), output: .file(printedToOutput),
      errors: .file(printedToErrors))
    var streams = [
      try PassedOnAsItGrows(
        printedToOutput, of: named(words), to: STDOUT_FILENO,
        named: areOne ? "standard output and standard error" : "standard output")
    ]
    if !areOne {
      streams.append(
        try PassedOnAsItGrows(
          printedToErrors, of: named(words), to: STDERR_FILENO, named: "standard error"))
    }
    defer { for stream in streams { try? stream.file.close() } }
    func passOn() throws -> Bool {
      var grew = false
      for at in streams.indices { grew = try streams[at].passOn() || grew }
      return grew
    }
    var silenceSoFar = SilenceOfAProgram(at: clock())
    do {
      while true {
        switch try program.wait(upTo: .milliseconds(100)) {
        case .ended(let end):
          _ = try passOn()
          return end
        case .running(let still): program = still
        }
        let now = clock()
        let printed = try passOn()
        toTheLine.look(at: now, printed: printed)
        _ = try silenceSoFar.look(at: now, printed: printed) {
          try streams.contains { try lastLine(of: $0.file).contains(waitsForTheScreen) }
        }
        if silenceSoFar.ran > programTimeBound {
          let stop = try program.stop()
          _ = try passOn()
          return stop.past(programTimeBound)
        }
        guard silenceSoFar.silent > .seconds(secondsOfSilenceOnASimulator) else { continue }
        // while it runs, as nothing is left to ask afterwards
        let stacks = stacksOfTheApps(builtIn: nil, on: udid, folder: folder)
        let stop = try program.stop()
        _ = try passOn()
        let mayStillRun = stop.mayStillRun.map { "\n\($0)" } ?? ""
        throw Refused(
          "\(stacks)\n\(named(words)) printed nothing for \(secondsOfSilenceOnASimulator) s, so one-gate simulator ended "
            + "it as hung: mend what it waited for (xcodebuild ends a test that waits for ever where it is given "
            + "-test-timeouts-enabled YES). One that prints nothing by design (xcodebuild -quiet, output sent into a file) "
            + "is to print what it does, or to be a step of \(descriptionFile) with \"\(DescriptionKey.simulator.rawValue)\", "
            + "which has its own bounds\(mayStillRun)")
      }
    } catch {
      // what it printed before a signal came is passed on too
      _ = try? passOn()
      throw error
    }
  }
}
