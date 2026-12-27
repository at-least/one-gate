import Foundation
import OneGateFixtures
import Synchronization
import Testing

@testable import OneGate
@testable import OneGateSteps

/// As Swift 6.4 prints it on Linux.
private let printedBySwift = """
  Thread 0 "KiteTests-test-" crashed:

  0      0x00007fa5dca9b247 sigsuspend + 71 in libc.so.6

  Thread 2 "DispatchWorker":

   0                      0x00007fa5dcafb5a7 clock_nanosleep + 71 in libc.so.6
   1 [ra]                 0x00007fa5dea23132 waitForTheString() + 33 in KiteTests.so at /home/a/kite/Sources/Kite/Kite.swift:2:54
   2 [ra] [thunk]         0x00007fa5dea22bf9 closure #1 in Kite.hang(in:) + 8 in my kitePackageTests.xctest at /home/a/kite/Tests/KiteTests/T.swift:4:36
   3 [ra]                 0x00007fa5dea21e61 $s9KiteTests4TestfMp_ + 32 in KiteTests.so at /tmp/swift-generated-sources/@__swiftmacro_9KiteTests.swift:7:16
   4 [async]              0x00007fa5dea21c80 parse(_:) + 9 in KiteTests.so at /home/a/kite/.build/checkouts/Parser/Parser.swift:6:1
   5 [async]              0x00007fef64956c70 specialized static Runner._runTestCase(_:within:in:) in libTesting.so
  """

/// As macOS 26's `sample -fullPaths` writes it.
private let readBySample = """
  Call graph:
      794 Thread_179260641   DispatchQueue_1: com.apple.main-thread  (serial)
      + 794 start  (in dyld) + 6992  [0x19a40dd54]
      +   794 main  (in KiteTests) + 132  [0x104ec1b40]  /<compiler-generated>/test_entry_point.swift:0
      794 Thread_179260648   DispatchQueue_15: com.apple.root.default-qos.cooperative  (concurrent)
        794 start_wqthread  (in libsystem_pthread.dylib) + 8  [0x19a7d1b9c]
          794 $s9KiteTests4TestfMp_@Sendable ()  (in KiteTests) + 1  [0x1029fe9a9]  /var/folders/v9/T/swift-generated-sources/@__swiftmacro_9KiteTests.swift:6
            794 closure #1 in Kite.hang(in:)  (in KiteTests) + 12  [0x1029fed54]  /home/a/kite/Tests/KiteTests/T.swift:4
              794 waitForTheString()  (in KiteTests) + 40  [0x1029ff170]  /home/a/kite/Sources/Kite/Kite.swift:2
                794 __semwait_signal  (in libsystem_kernel.dylib) + 8  [0x19a79a4c8]
  """

/// Neither what a macro wrote nor another package's file, though it is unpacked inside the repository, tells the reader
/// where to look.
@Test func aThreadIsToldByItsFramesInTheRepositorysOwnFiles() {
  let stood = [
    "waitForTheString() (Sources/Kite/Kite.swift:2)",
    "closure #1 in Kite.hang(in:) (Tests/KiteTests/T.swift:4)",
  ]
  #expect(framesByThread(printedBySwift: printedBySwift, root: "/home/a/kite") == [[], stood])
  #expect(framesByThread(readBySample: readBySample, root: "/home/a/kite") == [[], stood])
}

/// Another folder that ends as the repository's path does holds none of its files. The compiler writes a path as it was
/// given it, or with its links followed.
@Test func aFileIsTheRepositorysWhereItsPathBeginsWithTheRepositorys() throws {
  func stood(at file: String, root: String) -> [[String]] {
    let sampled = "8 Thread_1\n  8 waits()  (in A) + 1  [0x1]  \(file):2"
    let printed = "Thread 0 crashed:\n0 0x1 waits() + 1 in A at \(file):2:1"
    let bySample = framesByThread(readBySample: sampled, root: root)
    #expect(bySample == framesByThread(printedBySwift: printed, root: root), "\(file)")
    return bySample
  }
  #expect(stood(at: "/app/Sources/A.swift", root: "/app") == [["waits() (Sources/A.swift:2)"]])
  #expect(stood(at: "/external/app/Sources/A.swift", root: "/app") == [[]])
  #expect(stood(at: "/apple/A.swift", root: "/app") == [[]])
  #expect(stood(at: "/a/A.swift", root: "/") == [["waits() (a/A.swift:2)"]])
  try inFolder { folder in
    try write(["real/A.swift": ""], in: folder)
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/link", withDestinationPath: "\(folder)/real")
    for way in ["link", "real"] {
      #expect(
        stood(at: "\(folder)/\(way)/A.swift", root: "\(folder)/link") == [["waits() (A.swift:2)"]])
    }
  }
}

private let header = "*** Signal 3: Backtracing from 0x7f954409b247... done ***"

/// What Swift prints of a process that was sent SIGQUIT, `named` in its thread's name.
private func backtrace(of named: String) -> String {
  "\(header)\n\n*** Program crashed: Terminated at 0x00007f954409b247 ***\n\nThread 0 \"\(named)\" crashed:\n\n"
    + "Backtrace took 0.00s\n"
}

/// `before` was printed when the stacks were asked for, of `asked` processes, and `after` since.
private func parted(_ before: String, _ after: String, asked: Int = 1) -> StacksAmongTheOutput {
  StacksAmongTheOutput(
    of: Data((before + after).utf8), askedAt: before.utf8.count, processes: asked)
}

/// The tests go on beside the stacks and after them, and swift test tells last how they ended.
@Test func whatTheTestsPrintedAroundTheirStacksStaysTheirText() {
  let made = parted(
    "✔ Test one() passed\ntick 2", "0\n\n\(backtrace(of: "kite"))\n✘ Test two() failed\nended\n")
  #expect(made.text == "✔ Test one() passed\ntick 20\n\n\n✘ Test two() failed\nended")
  #expect(made.stacks == backtrace(of: "kite"))
  #expect(made.areWhole)
}

/// Such a line of a test's own, as of one that tests a program which prints its stacks, ends nothing.
@Test func aBacktraceThatATestPrintedIsItsText() {
  let planted = "\(header)\n\(backtrace(of: "planted"))"
  let first = parted("\(planted)one\n", "two\n\(backtrace(of: "kite"))three\n")
  #expect(first.text == "\(planted)one\ntwo\nthree")
  #expect(first.stacks == backtrace(of: "kite"))
  let since = parted("one\n", "\(planted)two\n\(backtrace(of: "kite"))three\n")
  #expect(since.text == "one\n\(planted)two\nthree")
  #expect(since.stacks == backtrace(of: "kite"))
  let none = parted("\(planted)one\n", "two\n")
  #expect(none.text == "\(planted)one\ntwo")
  #expect(none.stacks == nil)
}

@Test func theStacksOfEachProcessAskedAreTakenAndThoseCutOffAreSaidToBe() {
  let (one, two) = (backtrace(of: "one"), backtrace(of: "two"))
  let both = parted("", "\(one)between\n\(two)", asked: 2)
  #expect(both.stacks == one + two)
  #expect(both.text == "between")
  #expect(both.areWhole)
  let begun = "\(header)\n\nThread 0 \"two\" crashed:\n"
  let cut = parted("a\n", "\(one)between\n\(begun)", asked: 2)
  #expect(cut.stacks == one + begun)
  #expect(cut.text == "a\nbetween")
  #expect(!cut.areWhole)
}

/// Processes that print their stacks into one file as Swift does, a line at each look once they are asked.
private struct PrintingStacks {
  /// How many lines each prints, its end the last; those not named here print none.
  let lines: [Int32: Int]
  private var left: [(process: Int32, lines: Int)] = []
  private(set) var printed: [String] = []
  private(set) var ends = 0

  init(lines: [Int32: Int]) { self.lines = lines }

  mutating func ask(_ process: Int32) { left.append((process, lines[process] ?? 0)) }

  mutating func look() -> LookAtStacks {
    for at in left.indices where left[at].lines > 0 {
      left[at].lines -= 1
      printed.append("\(left[at].process)\(left[at].lines == 0 ? " ends" : "")")
      if left[at].lines == 0 { ends += 1 }
    }
    return LookAtStacks(ends: ends, printing: left.contains { $0.lines > 0 } ? .goesOn : .none)
  }
}

/// A clock that goes on by `step` each time it is asked: a machine under load may hold a thread for any time between two
/// steps of its work, and here it does so between every two.
private func clock(goingOnBy step: Duration) -> ClockOfBounds {
  let now = TimeOfATest()
  return {
    now.time.withLock { time in
      time += step
      return time
    }
  }
}

private final class TimeOfATest: Sendable {
  // one-owner: synchronous-caller: the clock is a function that is called and cannot await
  let time = Mutex(ContinuousClock.now)
}

@Test func eachProcessIsAskedForItsStacksOnceTheOneBeforeHasPrintedItsOwn() throws {
  var printing = PrintingStacks(lines: [11: 3, 12: 2, 13: 2])
  // 10 has ended before it could be asked
  let turns = try askedInTurn(
    [10, 11, 12, 13], within: .seconds(60), silentFor: .seconds(60), clock: clock(goingOnBy: .zero),
    ask: { process in
      if process == 10 { return false }
      printing.ask(process)
      return true
    }, look: { printing.look() })
  #expect(turns == TurnsOfStacks(asked: 3))
  #expect(printing.printed == ["11", "11", "11 ends", "12", "12 ends", "13", "13 ends"])
}

@Test func aProcessThatPrintsNoStacksKeepsTheNextFromItsTurnNoLongerThanItsSilence() throws {
  var printing = PrintingStacks(lines: [12: 2])
  var looksAtTheFirst = 0
  let turns = try askedInTurn(
    [11, 12], within: .seconds(3600), silentFor: .seconds(3), clock: clock(goingOnBy: .seconds(1)),
    ask: { process in
      printing.ask(process)
      return true
    },
    look: {
      if printing.printed.isEmpty { looksAtTheFirst += 1 }
      return printing.look()
    })
  #expect(turns == TurnsOfStacks(asked: 2))
  #expect(printing.printed == ["12", "12 ends"])
  // the third of the first process began 3 s after it was asked, and the one after it is the first of the second
  #expect(looksAtTheFirst == 4)
}

/// The ends counted for a turn are those seen before its process was asked and one more, and not one for each asked.
@Test func aProcessThatPrintedNoStacksKeepsNoLaterOnesFromTheirTurns() throws {
  var printing = PrintingStacks(lines: [12: 2, 13: 2])
  var (asked, looks) = (Int32(0), [Int32: Int]())
  let turns = try askedInTurn(
    [11, 12, 13], within: .seconds(3600), silentFor: .seconds(3),
    clock: clock(goingOnBy: .seconds(1)),
    ask: { process in
      asked = process
      printing.ask(process)
      return true
    },
    look: {
      looks[asked, default: 0] += 1
      return printing.look()
    })
  #expect(turns == TurnsOfStacks(asked: 3))
  // each of the later two is over at the look that sees its end
  #expect(looks[12] == 2)
  #expect(looks[13] == 2)
}

/// Else the stacks of the next would be mixed with its own.
@Test func aProcessIsSilentOnlyByALookThatBeganOnceItsTimeWasOver() throws {
  var printing = PrintingStacks(lines: [11: 2, 12: 2])
  let now = TimeOfATest()
  var isTheFirstLook = true
  let turns = try askedInTurn(
    [11, 12], within: .seconds(3600), silentFor: .seconds(2),
    clock: { now.time.withLock { $0 } },
    ask: { process in
      printing.ask(process)
      return true
    },
    look: {
      guard isTheFirstLook else { return printing.look() }
      // it begins as the process is asked, sees nothing, and ends once the silence is over
      isTheFirstLook = false
      now.time.withLock { $0 += .seconds(10) }
      return LookAtStacks(ends: 0, printing: .none)
    })
  #expect(turns == TurnsOfStacks(asked: 2))
  #expect(printing.printed == ["11", "11 ends", "12", "12 ends"])
}

@Test func theProcessesForWhoseStacksNoTimeWasLeftAreNamed() throws {
  var printing = PrintingStacks(lines: [11: .max])
  let turns = try askedInTurn(
    [11, 12, 13], within: .seconds(60), silentFor: .seconds(60),
    clock: clock(goingOnBy: .seconds(10)),
    ask: { process in
      printing.ask(process)
      return true
    }, look: { printing.look() })
  #expect(turns == TurnsOfStacks(asked: 1, notAsked: [12, 13]))
  #expect(turns.saidOfThoseNotAsked.hasSuffix("were over with the ones before: process 12, 13"))
  #expect(TurnsOfStacks(asked: 1).saidOfThoseNotAsked == "")
}

/// The cause is said by the stop alone only where it is the stop's too: one of another time or with another mend is another.
@Test func whyTheProcessesOfAHungRunAreNotNamedIsSaidOnceForOneCauseAndTwiceForTwo() {
  let cause = MayStillRun.NotKnown(why: "no file was left to open", mend: "Close some")
  let notNamed = ProcessesNotNamed(
    said: "they cannot be named (no file was left to open)", cause: cause)
  func reason(beside cause: MayStillRun.NotKnown?) -> String {
    notNamed.reason(
      beside: Stop(
        after: nil, isKilled: false, mayStillRun: MayStillRun(program: 7, notKnown: cause)))
  }
  #expect(reason(beside: cause).hasSuffix("for the cause told below with what may still run"))
  var another = cause
  another.when = .asTheSignalCame
  another.mend = nil
  #expect(reason(beside: another) == notNamed.said)
  #expect(reason(beside: nil) == notNamed.said)
}

/// Those a busy thread went by in turn called each other nowhere, and the sums that follow the threads are of none.
@Test func ofSeveralWaysABusyThreadIsToldByTheOneMostLooksMet() {
  let sampled = """
    Call graph:
        718 Thread_180031282   DispatchQueue_1: com.apple.main-thread  (serial)
          718 main  (in spin) + 12  [0x1048d8684]  /a/spin/s.swift:4
            240 spins()  (in spin) + 40  [0x1048d86b8]  /a/spin/s.swift:3
            + 239 looksLeft(_:)  (in spin) + 180,532,...  [0x1048d8950,0x1048d8ab0,...]  /a/spin/s.swift:1,7
            478 spins()  (in spin) + 52  [0x1048d86c4]  /a/spin/s.swift:3
              468 looksRight(_:)  (in spin) + 184  [0x1048d8954]  /a/spin/s.swift:0
              + 318 IndexingIterator.next()  (in libswiftCore.dylib) + 620  [0x18cd1adc8]
              10 looksRight(_:)  (in spin) + 200,204,...  [0x1048d8964,0x1048d8968,...]  /a/spin/s.swift:2,2,...

    Total number in stack (recursive counted multiple, when >=5):
            956     looksLeft(_:)  (in spin) + 0  [0x1048d8950]  /a/spin/s.swift:1
    """
  #expect(
    framesByThread(readBySample: sampled, root: "/a/spin") == [
      ["looksRight(_:) (s.swift)", "spins() (s.swift:3)", "main (s.swift:4)"]
    ])
  let left = sampled.replacing("478 spins", with: "200 spins")
  #expect(
    framesByThread(readBySample: left, root: "/a/spin") == [
      ["looksLeft(_:) (s.swift:1)", "spins() (s.swift:3)", "main (s.swift:4)"]
    ])
}

@Test func theProgramOfAProcessIsNamedForAsLongAsItRuns() {
  #expect(programOf(2_147_483_000) == .gone)
  guard case .named(let own) = programOf(getpid()) else {
    Issue.record("programOf(getpid()) named no program but gave \(programOf(getpid()))")
    return
  }
  #expect(!own.isEmpty)
}

#if os(Linux)
  /// Linux names nobody the program of a process whose file may be run and not read, as it names no other user's: that is
  /// told from a process that has ended.
  @Test(
    .enabled(
      if: geteuid() != 0,
      "root is told the program of each process, so none is without a name: run this test as another user"
    )
  )
  func aProcessWhoseProgramTheSystemDoesNotNameIsNotTakenForOneThatHasEnded() throws {
    try inFolder { folder in
      let program = "\(folder)/cat"
      try FileManager.default.copyItem(atPath: "/bin/cat", toPath: program)
      try makeExecutable(program)
      try FileManager.default.setAttributes([.posixPermissions: 0o111], ofItemAtPath: program)
      let running = Process()
      running.executableURL = URL(fileURLWithPath: program)
      let (given, printed) = (Pipe(), Pipe())
      (running.standardInput, running.standardOutput) = (given, printed)
      try running.run()
      defer {
        // not by SIGTERM, which a test's thread may have blocked, and so what it starts
        kill(running.processIdentifier, SIGKILL)
        running.waitUntilExit()
      }
      // until the process runs its own program, the system names the one that started it, which is this test's: the copy
      // gives back what it is given once it runs
      try given.fileHandleForWriting.write(contentsOf: Data("runs\n".utf8))
      let said = try printed.fileHandleForReading.read(upToCount: 5)
      try #require(said == Data("runs\n".utf8), "the copy of cat did not run")
      #expect(programOf(running.processIdentifier) == .notRead(why: "Permission denied"))
    }
  }
#endif
