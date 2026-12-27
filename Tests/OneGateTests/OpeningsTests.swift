import Foundation
import OneGateFixtures
import Synchronization
import Testing

@testable import OneGateSteps

/// How many of the signals below the handler has taken.
// one-owner: signal-handler: the handler adds to it, and the test reads whether any came
private let taken = Atomic(0)

/// Has SIGUSR1 interrupt a call that waits, which one set with SA_RESTART, as `signal` sets it, does not.
private func setAHandlerThatInterrupts() {
  var action = sigaction()
  let handler: @convention(c) (Int32) -> Void = { _ in
    taken.add(1, ordering: .sequentiallyConsistent)
  }
  #if canImport(Darwin)
    unsafe action.__sigaction_u.__sa_handler = handler
  #else
    unsafe action.__sigaction_handler.sa_handler = handler
  #endif
  unsafe sigaction(SIGUSR1, &action, nil)
}

/// The thread that makes it, for a signal to be sent to: a pointer on macOS and a number on Linux.
private struct ThreadToSignal: Sendable {
  #if canImport(Darwin)
    /// Where the pointer goes.
    private let its = unsafe UInt(bitPattern: pthread_self())

    func send(_ signal: Int32) {
      if let its = unsafe pthread_t(bitPattern: its) { _ = unsafe pthread_kill(its, signal) }
    }
  #else
    private let its = pthread_self()

    func send(_ signal: Int32) { _ = pthread_kill(its, signal) }
  #endif
}

/// An opening on a thread of its own, and what it came to.
private struct OpeningUnderWay {
  var thread: ThreadToSignal?
  var answer: Int32?
}

/// An opening to read the pipe `pipe` of `folder`, which answers a descriptor or what it read: a number below 0 is the
/// error.
private struct Opening: Sendable {
  var readsToTheEnd = false
  let answer: @Sendable (_ folder: Int32, _ pipe: String) -> Int32
}

/// What a test does while the opening is under way, to have it answer.
private struct Meanwhile {
  let pipe: String
  let isAnswered: () -> Bool
  /// Sends nothing once the opening has answered, as its thread may have ended then.
  let send: (_ signal: Int32) -> Void
  /// Between two tries. Fails the test where the opening has not answered in the time in which a test gives up.
  let pause: () throws -> Void
}

/// What `opening` answers for a pipe with a name that nobody has opened to write, so that it waits. Its thread takes
/// `signals`, and `meanwhile` returns once it has made the opening answer.
private func answer(
  of opening: Opening, taking signals: [Int32], meanwhile: (Meanwhile) throws -> Void
) throws -> Int32 {
  try inFolder { folder in
    let pipe = "\(folder)/pipe"
    try #require(unsafe mkfifo(pipe, 0o600) == 0)
    let holding = unsafe open(folder, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    try #require(holding >= 0)
    defer { close(holding) }
    let underWay = Mutex(OpeningUnderWay())
    Thread.detachNewThread {
      // the thread of the pool that a test runs on blocks signals, and this one has that of it
      var these = sigset_t()
      unsafe sigemptyset(&these)
      for signal in signals { unsafe sigaddset(&these, signal) }
      unsafe pthread_sigmask(SIG_UNBLOCK, &these, nil)
      let own = ThreadToSignal()
      underWay.withLock { $0.thread = own }
      let answer = opening.answer(holding, pipe)
      underWay.withLock { $0.answer = answer }
    }
    let limit = ContinuousClock.now + .seconds(secondsUntilATestGivesUp)
    let pause = {
      try #require(
        ContinuousClock.now < limit,
        "the opening has not answered in \(secondsUntilATestGivesUp) s")
      usleep(10_000)
    }
    while underWay.withLock({ $0.thread == nil }) { try pause() }
    let isAnswered = { underWay.withLock { $0.answer != nil } }
    try meanwhile(
      Meanwhile(
        pipe: pipe, isAnswered: isAnswered,
        send: { signal in
          underWay.withLock { if $0.answer == nil { $0.thread?.send(signal) } }
        }, pause: pause))
    while !isAnswered() { try pause() }
    return try #require(underWay.withLock { $0.answer })
  }
}

/// Opens the pipe to write, which ends the wait of an opening to read it, until the opening has answered. The system refuses
/// with ENXIO where no reader stands in its opening, as one does not that has not come there yet, or that a signal has just
/// interrupted. The writer is then held, but for an opening that reads to the pipe's end, which answers only once the writer
/// is closed: that one is given it from one try to the next, and again for as long as it has not answered.
private func write(to opening: Meanwhile, closingBetweenTries: Bool) throws {
  var writer: Int32 = -1
  defer { if writer >= 0 { close(writer) } }
  while !opening.isAnswered() {
    if writer < 0 {
      writer = unsafe open(opening.pipe, O_WRONLY | O_NONBLOCK | O_CLOEXEC)
      let refusal = errno
      if writer < 0 { try #require(refusal == ENXIO, "\(systemsWords(of: refusal))") }
    }
    try opening.pause()
    if closingBetweenTries, writer >= 0 {
      close(writer)
      writer = -1
    }
  }
}

private func orItsError(_ descriptor: Int32) -> Int32 { descriptor >= 0 ? descriptor : -errno }

private let openings: [Opening] = [
  Opening { _, pipe in orItsError(unsafe openUninterrupted(pipe, O_RDONLY | O_CLOEXEC)) },
  Opening { folder, _ in
    orItsError(unsafe openatUninterrupted(folder, "pipe", O_RDONLY | O_CLOEXEC))
  },
  // what a run reads of a repository
  Opening(readsToTheEnd: true) { _, pipe in
    do throws(NotRead) { return Int32(try bytes(ofFile: pipe).count) } catch {
      return -(systemsCode(of: error)?.rawValue ?? EIO)
    }
  },
]

/// In a process of its own, as the handler is the whole process's. Each signal is sent once the one before it was taken,
/// and the writer comes after the last. That a signal was taken does not tell that it came while the thread waited in the
/// opening: one that came before it did shows nothing. Where all five did, an opening that is not called again passes,
/// which is a matter of time; nothing fails or hangs by it.
@Test func anOpeningThatASignalInterruptsGoesOn() async {
  await #expect(processExitsWith: .success) {
    setAHandlerThatInterrupts()
    for opening in openings {
      let before = taken.load(ordering: .sequentiallyConsistent)
      let answer = try answer(of: opening, taking: [SIGUSR1]) { meanwhile in
        for _ in 1...5 where !meanwhile.isAnswered() {
          try meanwhile.pause()
          let takenByThen = taken.load(ordering: .sequentiallyConsistent)
          meanwhile.send(SIGUSR1)
          while taken.load(ordering: .sequentiallyConsistent) == takenByThen,
            !meanwhile.isAnswered()
          {
            try meanwhile.pause()
          }
        }
        try meanwhile.pause()
        try write(to: meanwhile, closingBetweenTries: opening.readsToTheEnd)
      }
      #expect(taken.load(ordering: .sequentiallyConsistent) > before)
      #expect(answer >= 0, "\(systemsWords(of: -answer))")
    }
  }
}

/// Else a run that waits at a pipe which nobody writes to would end by no signal. No writer comes here, as one would let
/// the opening end well. A signal that comes before the thread waits interrupts nothing, so one is sent until the opening
/// answers: after the SIGTERM a SIGUSR1, as a second SIGTERM would end the process at once.
@Test func anOpeningThatWaitsIsGivenUpOnceASignalAsksTheRunToEnd() async {
  await #expect(processExitsWith: .success) {
    try handleSignals()
    for opening in openings {
      // of a run that is asked already it is given up at any signal
      var signal = interruptingSignal != nil ? SIGUSR1 : SIGTERM
      setAHandlerThatInterrupts()
      let answer = try answer(of: opening, taking: [SIGTERM, SIGUSR1]) { meanwhile in
        while !meanwhile.isAnswered() {
          meanwhile.send(signal)
          signal = SIGUSR1
          try meanwhile.pause()
        }
      }
      #expect(answer == -EINTR)
    }
  }
}

/// What a program of the cleanup printed is read once a signal came, and one signal more is to lose none of it.
@Test func anOpeningOfAFileOrAFolderIsNeverGivenUpForItWaitsForNoProgram() throws {
  try inFolder { folder in
    try write(["file": ""], in: folder)
    try #require(unsafe mkfifo("\(folder)/pipe", 0o600) == 0)
    for (name, mayWait) in [("file", false), (".", false), ("none", false), ("pipe", true)] {
      #expect(unsafe mayWaitForAProgram(AT_FDCWD, "\(folder)/\(name)") == mayWait, "\(name)")
    }
    let pipe = unsafe openUninterrupted("\(folder)/pipe", O_RDONLY | O_NONBLOCK | O_CLOEXEC)
    let file = unsafe openUninterrupted("\(folder)/file", O_RDONLY | O_CLOEXEC)
    defer {
      close(pipe)
      close(file)
    }
    #expect(readMayWaitForAProgram(pipe))
    #expect(!readMayWaitForAProgram(file))
  }
}

/// Foundation, which read it before, gives an opening that was interrupted as its error.
@Test func aFileIsReadWholeWhateverLengthTheSystemTellsOfIt() throws {
  try inFolder { folder in
    let whole = Data((0..<(3 * bytesReadAtOnce + 1)).map { UInt8(truncatingIfNeeded: $0) })
    try whole.write(to: URL(fileURLWithPath: "\(folder)/long"))
    #expect(try bytes(ofFile: "\(folder)/long") == whole)
    try Data().write(to: URL(fileURLWithPath: "\(folder)/empty"))
    #expect(try bytes(ofFile: "\(folder)/empty").isEmpty)
    #if os(Linux)
      #expect(try textOfAll(ofFile: "/proc/self/status").contains("\nPid:\t\(getpid())\n"))
    #endif
    let none = #expect(throws: NotRead.self) { try bytes(ofFile: "\(folder)/none") }
    #expect(none?.isGone == true)
    #expect(none.map { systemsCode(of: $0) } == .ENOENT)
    let ofAFolder = #expect(throws: NotRead.self) { try bytes(ofFile: folder) }
    #expect(ofAFolder?.why == systemsWords(of: EISDIR))
  }
}
