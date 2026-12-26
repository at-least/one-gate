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

/// What `opening` answers for a pipe with a name that nobody has opened to write, so that it waits: a number below 0 is
/// the error. `signal` is sent to its thread `times` times meanwhile, and then a writer opens the pipe.
private func answer(
  of opening: @escaping @Sendable (_ folder: Int32, _ pipe: String) -> Int32,
  to signal: Int32, sent times: Int
) throws -> Int32 {
  try inFolder { folder in
    let pipe = "\(folder)/pipe"
    try #require(unsafe mkfifo(pipe, 0o600) == 0)
    let holding = unsafe open(folder, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    try #require(holding >= 0)
    defer { close(holding) }
    let underWay = Mutex(OpeningUnderWay())
    let ended = DispatchSemaphore(value: 0)
    Thread.detachNewThread {
      // the thread of the pool that a test runs on blocks signals, and this one has that of it
      var these = sigset_t()
      unsafe sigemptyset(&these)
      unsafe sigaddset(&these, signal)
      unsafe pthread_sigmask(SIG_UNBLOCK, &these, nil)
      let own = ThreadToSignal()
      underWay.withLock { $0.thread = own }
      let answer = opening(holding, pipe)
      underWay.withLock { $0.answer = answer }
      ended.signal()
    }
    for _ in 1...times {
      // a moment for the thread to come to the opening and to wait there, or to come back to it from the signal before
      usleep(20_000)
      underWay.withLock { if $0.answer == nil { $0.thread?.send(signal) } }
    }
    usleep(20_000)
    // where the opening has given up, nobody reads, and this one is refused
    let writer = unsafe open(pipe, O_WRONLY | O_NONBLOCK | O_CLOEXEC)
    // held for as long as an opening takes to see it, and no longer, as what reads the pipe to its end waits for that
    for _ in 1...50 where underWay.withLock({ $0.answer == nil }) { usleep(10_000) }
    if writer >= 0 { close(writer) }
    ended.wait()
    return try #require(underWay.withLock { $0.answer })
  }
}

private func orItsError(_ descriptor: Int32) -> Int32 { descriptor >= 0 ? descriptor : -errno }

private let openings: [@Sendable (_ folder: Int32, _ pipe: String) -> Int32] = [
  { _, pipe in orItsError(unsafe openUninterrupted(pipe, O_RDONLY | O_CLOEXEC)) },
  { folder, _ in orItsError(unsafe openatUninterrupted(folder, "pipe", O_RDONLY | O_CLOEXEC)) },
  // what a run reads of a repository
  { _, pipe in
    do throws(NotRead) { return Int32(try bytes(ofFile: pipe).count) } catch {
      return -(systemsCode(of: error)?.rawValue ?? EIO)
    }
  },
]

/// In a process of its own, as the handler is the whole process's.
@Test func anOpeningThatASignalInterruptsGoesOn() async {
  await #expect(processExitsWith: .success) {
    setAHandlerThatInterrupts()
    for opening in openings {
      let before = taken.load(ordering: .sequentiallyConsistent)
      let answer = try answer(of: opening, to: SIGUSR1, sent: 5)
      #expect(taken.load(ordering: .sequentiallyConsistent) > before)
      #expect(answer >= 0, "\(systemsWords(of: -answer))")
    }
  }
}

/// Else a run that waits at a pipe which nobody writes to would end by no signal.
@Test func anOpeningThatWaitsIsGivenUpOnceASignalAsksTheRunToEnd() async {
  await #expect(processExitsWith: .success) {
    try handleSignals()
    for opening in openings {
      // of a run that is asked already it is given up at any signal
      let signal = interruptingSignal != nil ? SIGUSR1 : SIGTERM
      setAHandlerThatInterrupts()
      let answer = try answer(of: opening, to: signal, sent: 1)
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
