import Foundation
import Synchronization

// MARK: What is held

/// A lock of OneGate's that one process at a time holds: a file held by `flock`, which the kernel lets go of once the
/// process has ended, however it ended. Whoever waits for it stands in a line beside it (`PlaceInTheLine`) and is told who
/// holds it (`HolderOfALock`), by the one way there is to wait (`waitUntilHeld`).
private struct Lock {
  let path: String
  /// What it guards, as each line about it says it.
  let what: String
  /// What else than to leave it be may be done by a program that would wait for the run that started it.
  var elsewhere = ""
  /// Where the file cannot be opened, why that ends the run, and what mends it.
  var fixOfNoFile = ""
}

/// Holds the machine's one run of the gate `name` until this process ends, after waiting for another to end: two runs
/// at once share the machine's cores, containers and daemons. The file is in the home folder, as a cleaner of the
/// temporary folder deletes a file it takes for old though a run holds it; it is closed on exec, so no program the
/// gate starts holds it after the gate. One that is `givingWay` (`one-gate test --all --give-way`) ends once another waits.
/// It is taken after the checkout's (`holdTheCheckout`) by every run that takes both, so no two wait for each other.
package func holdTheGateLock(
  named name: String, givingWay gives: Bool, sayingEach period: Duration = .seconds(60),
  say: (Line) -> Void
) throws {
  try holdTheGateLock(
    named: name, in: "\(NSHomeDirectory())/\(locksFolderInHome)", givingWay: gives,
    sayingEach: period, say: say)
}

package func holdTheGateLock(
  named name: String, in folder: String, givingWay gives: Bool,
  sayingEach period: Duration = .seconds(60),
  say: (Line) -> Void
) throws {
  if let why = nameRefusal(name, of: "gate lock") { throw Refused(why) }
  try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
  try holdToTheEnd(
    Lock(
      path: "\(folder)/\(name).lock", what: "the lock of the gate \(name)",
      fixOfNoFile:
        ": every run on the machine looks for it there: where this one runs in a sandbox, let it write in that folder"
    ), givingWay: gives, sayingEach: period, say: say)
}

/// Has the gates that this process starts in the checkout it holds go on in it: `HolderForATry.value` of this process, by
/// which such a one finds that a process above it holds the checkout for it. No program of a step has it
/// (`variablesOfOneGate`), nor has the gate in a container (`variablesOfARun`).
package let holdsTheCheckoutVariable = "ONE_GATE_HOLDS_THE_CHECKOUT"

/// The process that holds a checkout for the gates it starts there.
package struct HolderForATry {
  let process: Int32
  /// The set of numbers that `process` is one of (`numbersOfProcesses`): in another container or sandbox the same number
  /// is another process's, or no one's.
  let numbers: String

  /// Refused where the system does not say of which set it is, as no try could tell then whether it still runs.
  package init(process: Int32 = getpid()) throws {
    self.process = process
    numbers = try numbersOfProcesses()
  }

  init(process: Int32, numbers: String) { (self.process, self.numbers) = (process, numbers) }

  /// Read back from its `value`.
  init?(_ value: String) {
    let words = value.split(separator: " ", maxSplits: 1)
    guard words.count == 2, let process = Int32(words[0]) else { return nil }
    self.init(process: process, numbers: String(words[1]))
  }

  package var value: String { "\(process) \(numbers)" }

  enum Standing { case holds, hasEnded, isNotOfHere }

  /// How it stands to a gate that has the processes `above` it, whose own number is one of `here`. One that is no longer
  /// above it has ended, which is known only where its number is known to be one of the same set.
  func standing(above: [Int32], numbers here: String) -> Standing {
    guard numbers == here else { return .isNotOfHere }
    if above.contains(process) { return .holds }
    return here == numbersNotKnown ? .isNotOfHere : .hasEnded
  }
}

/// Holds the checkout whose root is `root` until this process ends, after waiting for another run of its gate to end: two
/// at once would write each other's build products, and a step of the one would test what a step of the other is writing.
/// The file is in the checkout's own git folder, a linked worktree's in that worktree's, so runs in two worktrees, or in
/// two clones, wait for none of this.
///
/// A gate that the holder started for its own run, a try of a run nobody watches, holds a second file until it has ended,
/// and ends once the holder has, killed with no word to it. It goes on for a while then, until it has seen that and has
/// cleaned up, so whoever takes the first file waits for the second too before it begins. One whose holder has ended before
/// it asks for the first time ends the same way, and takes neither. Where the system does not say which processes are above
/// this one, that is nobody's end: it is refused with the system's words, or, once it runs, ended with them.
package func holdTheCheckout(
  _ root: String, givingWay gives: Bool, sayingEach period: Duration = .seconds(60),
  say: (Line) -> Void
) throws {
  let folder = try answer(git(["rev-parse", "--absolute-git-dir"]), in: root)
  func lock(_ file: String, _ what: String) -> Lock {
    Lock(
      path: "\(folder)/\(file).lock", what: what,
      elsewhere: ", or have it run in a clone or a worktree of its own",
      fixOfNoFile:
        ": a run of the gate holds its checkout by this file, so that no other works in it meanwhile: where it runs in a "
        + "sandbox, let it write there"
    )
  }
  let ofATry = lock(
    "gate-run.try", "the checkout \(root), in which a try of a run that was killed goes on")
  if let value = environmentOfTheGate[holdsTheCheckoutVariable] {
    let holder = HolderForATry(value)
    let process = holder?.process ?? 0
    let hasEnded =
      "gate: process \(process), which held the checkout \(root) for this run, has ended, so this one ends, as another "
      + "may work there now"
    switch try holder?.standing(above: processesAbove(), numbers: numbersOfProcesses()) {
    case .holds:
      Thread.detachNewThread {
        do {
          while try processesAbove().contains(process) { sleep(1) }
          endThisRun(saying: .passed(hasEnded))
        } catch {
          endThisRun(
            saying: .failed(
              "gate: whether process \(process), which held the checkout \(root) for this run, has ended is not known, so "
                + "this one ends, as another may work there now: \(error)"))
        }
      }
      _ = try holding(ofATry, asksOthersToGiveWay: false, sayingEach: period, say: say)
      // one that took the checkout before this held the file found it free, and is at work
      if try !processesAbove().contains(process) { throw Refused(hasEnded) }
      return
    case .hasEnded:
      endThisRun(saying: .passed(hasEnded))
      throw Refused(hasEnded)
    case .isNotOfHere, nil:
      say(
        .passed(
          "gate: \(holdsTheCheckoutVariable) is \(value), which names no process of the container, the sandbox or the "
            + "machine that this run is in, so this run takes the checkout for itself"))
    }
  }
  try holdToTheEnd(
    lock("gate-run", "the checkout \(root)"), givingWay: gives, sayingEach: period, say: say)
  LocksHeld.ofThisProcess.letGo(
    of: try holding(ofATry, asksOthersToGiveWay: false, sayingEach: period, say: say))
}

private func holdToTheEnd(
  _ lock: Lock, givingWay gives: Bool, sayingEach period: Duration, say: (Line) -> Void
) throws {
  // one that gives way asks nobody to
  let held = try holding(lock, asksOthersToGiveWay: !gives, sayingEach: period, say: say)
  if gives { try endOnceAnotherWaits(for: lock.what, at: held.files.waiting) }
}

/// `work`'s answer, with the file `path` held for it, after waiting for another that holds it; `what` names what the file
/// guards. Two threads of one process wait for each other as two processes do, and one that holds it already waits for
/// itself without end. Where `end` is given, another that holds it is waited for no longer than that, and past it the wait
/// is refused, saying who holds it. `flock` is the system's, which a test gives another of.
package func whileHolding<Made>(
  _ path: String, what: String, until end: ContinuousClock.Instant? = nil,
  sayingEach period: Duration = .seconds(60), flock: CallOfFlock = flock, say: (Line) -> Void,
  _ work: () throws -> Made
) throws -> Made {
  let held = try holding(
    Lock(path: path, what: what), asksOthersToGiveWay: false, until: end, sayingEach: period,
    flock: flock, say: say)
  defer { LocksHeld.ofThisProcess.letGo(of: held) }
  return try work()
}

/// Takes the lock in its turn, and says beside it that this process holds it.
///
/// The lock's file may be removed by anyone, as `*.lock` in git's folder is after a git that was killed, and is made anew by
/// the next run, which could then hold that one beside whoever holds the first. So a lock that `flock` gave counts only for
/// the file that has the name still, and where no other living process says that it holds the lock.
private func holding(
  _ lock: Lock, asksOthersToGiveWay: Bool, until end: ContinuousClock.Instant? = nil,
  sayingEach period: Duration, flock call: CallOfFlock = flock, say: (Line) -> Void
) throws -> HeldLock {
  while true {
    let held = try heldForNow(
      lock, asksOthersToGiveWay: asksOthersToGiveWay, until: end, sayingEach: period, flock: call,
      say: say)
    // looked at once this one's own words stand beside it, by which another that made the file anew leaves the lock to it
    if isStillNamed(held.files.lock, held.lock) {
      LocksHeld.ofThisProcess.add(held)
      return held
    }
    held.letGo()
  }
}

/// `holding`, of a file that may have been removed before this one's words stood beside it.
private func heldForNow(
  _ lock: Lock, asksOthersToGiveWay: Bool, until end: ContinuousClock.Instant?,
  sayingEach period: Duration, flock call: CallOfFlock = flock, say: (Line) -> Void
) throws -> HeldLock {
  var descriptor = try opened(lock.path, by: "which \(lock.what) is held", fix: lock.fixOfNoFile)
  var waiting: Int32?
  defer { if let waiting { letGo(of: waiting) } }
  do {
    let files = try FilesOfALock(of: lock.path)
    let place = try PlaceInTheLine(for: files, flock: call)
    var before = PlaceInTheLine.Before()
    func refuseToWaitForWhatStartedThis(_ holder: HolderOfALock) throws {
      // asked of one above this run alone: what its numbers are is nothing to a wait for any other
      guard try processesAbove().contains(holder.process), try holder.isNumberedAsHere() else {
        return
      }
      throw Refused(
        "this run would wait for itself for ever: \(lock.what) (\(files.lock)) is held by the run that started it, "
          + "\(holder.said(at: Date())): take \(HolderOfALock.thisProcess(since: Date(), work: nil).command) out of "
          + "what that one runs\(lock.elsewhere)")
    }
    do {
      try waitUntilHeld(
        lock.what, at: files.lock, until: end, sayingEach: period, say: say,
        waits: {
          if asksOthersToGiveWay, waiting == nil {
            waiting = try heldWithOthers(files.waiting)
          }
        },
        whoHoldsIt: {
          let holder = try files.theHolder()
          if let holder { try refuseToWaitForWhatStartedThis(holder) }
          return WhoHoldsALock(
            holder: holder, before: before.count, passedOver: before.saidOfThePassedOver
          ) {
            guard let first = before.first,
              try takesAtOnce(descriptor, LOCK_SH, files.lock, by: "which \(lock.what) is held")
            else {
              return
                "what holds it has not said who it is, as a OneGate from before these words never does: "
                + named(byLsofOf: files.lock)
            }
            flock(descriptor, LOCK_UN)
            return
              "nobody holds it at this moment, and it goes first to one that began to wait before this run: "
              + named(byLsofOf: first)
          }
        },
        takes: {
          before = try place.waitingBefore()
          guard before.count == 0 else { return false }
          if !isStillNamed(files.lock, descriptor) {
            let another = try opened(
              files.lock, by: "which \(lock.what) is held", fix: lock.fixOfNoFile)
            letGo(of: descriptor)
            descriptor = another
          }
          guard
            try takesAtOnce(descriptor, LOCK_EX, files.lock, by: "which \(lock.what) is held")
          else { return false }
          if try isStillNamed(files.lock, descriptor) && !files.isSaidToBeHeld() { return true }
          flock(descriptor, LOCK_UN)
          return false
        })
      // a later wait may be longer for it, so it is said by one that waited for nothing too
      if let passedOver = before.saidOfThePassedOver {
        say(.passed("one-gate: \(lock.what) (\(files.lock)): \(passedOver)"))
      }
    } catch {
      place.leave()
      throw error
    }
    let since = Date()
    return HeldLock(
      files: files, lock: descriptor, since: since,
      holder: try place.becomeTheHolder(saying: .thisProcess(since: since, work: workNow())))
  } catch {
    letGo(of: descriptor)
    throw error
  }
}

/// A lock that this process holds.
private struct HeldLock {
  let files: FilesOfALock
  let lock: Int32
  let since: Date
  /// Of the file that says so.
  var holder: Int32
  /// As that file says it (`HolderOfALock.printedAt`).
  var printedAt: Date?

  /// The words beside it go first, so none that waits takes them for those of the next holder.
  func letGo() {
    // another's where the lock's own file was removed, and made anew by that one
    if isStillNamed(files.holder, holder) { unsafe unlink(files.holder) }
    OneGateSteps.letGo(of: holder)
    OneGateSteps.letGo(of: lock)
  }
}

/// The locks this process holds, whose files tell those that wait what it does.
private final class LocksHeld: Sendable {
  static let ofThisProcess = LocksHeld()

  // one-owner: outside-the-process: the files beside each lock by which others are told what its holder does, written by one thread at a time
  private let held = Mutex<[HeldLock]>([])

  func add(_ lock: HeldLock) { held.withLock { $0.append(lock) } }

  func letGo(of lock: HeldLock) {
    held.withLock { held in
      guard let at = held.firstIndex(where: { $0.lock == lock.lock }) else { return }
      held.remove(at: at).letGo()
    }
  }

  /// One that cannot be told leaves what was told before, whose time says how old it is: answers why, for each lock that it
  /// is so of, but where a signal ends this run, which is no fault of the file's.
  func tell(_ work: HolderOfALock.Work?) -> [String] {
    held.withLock { held in held.indices.compactMap { Self.say(work, in: &held[$0]) } }
  }

  /// As `tell`, of when what runs under the lock at `path` printed last, in the file of that lock alone.
  func tell(printedAt: Date?, under path: String, work: HolderOfALock.Work?) throws -> [String] {
    let lock = try FilesOfALock(of: path).lock
    return held.withLock { held in
      held.indices.filter { held[$0].files.lock == lock }.compactMap {
        held[$0].printedAt = printedAt
        return Self.say(work, in: &held[$0])
      }
    }
  }

  private static func say(_ work: HolderOfALock.Work?, in lock: inout HeldLock) -> String? {
    guard isStillNamed(lock.files.holder, lock.holder) else { return nil }
    do {
      let new = try PlaceInTheLine(for: lock.files).becomeTheHolder(
        saying: .thisProcess(since: lock.since, work: work, printedAt: lock.printedAt))
      OneGateSteps.letGo(of: lock.holder)
      lock.holder = new
    } catch {
      if interruptingSignal == nil { return "\(error)" }
    }
    return nil
  }
}

/// Tells those that wait for the lock at `path` when what its holder runs printed last, nil where nothing runs that is
/// looked at. The run goes on where they cannot be told, as it holds the lock all the same.
func tellThoseThatWait(printedAt: Date?, under path: String) {
  do {
    for why in try LocksHeld.ofThisProcess.tell(
      printedAt: printedAt, under: path, work: workNow())
    {
      throw Refused(why)
    }
  } catch {
    say(
      .failed(
        "gate: those that wait for \(path) are not told when what runs printed last: \(error)"))
  }
}

/// Tells those that wait for what this process holds that it does another thing now, and answers why, for each lock whose
/// waiters it could not tell.
func tellThoseThatWait(_ work: HolderOfALock.Work?) -> [String] {
  LocksHeld.ofThisProcess.tell(work)
}

// MARK: The wait

/// What one that waits knows of the lock.
private struct WhoHoldsALock {
  let holder: HolderOfALock?
  /// How many began to wait before it, and are given the lock first.
  let before: Int
  /// What is said of one that began to wait before it and is not given the lock first.
  let passedOver: String?
  /// What a line says where no holder is known, asked as that line is said and no sooner.
  let ofNone: () throws -> String

  func said() throws -> String {
    let who = try holder.map { "held \($0.said(at: Date()))" } ?? ofNone()
    let others =
      before == 0
      ? "" : before == 1 ? "1 other waits before this run" : "\(before) others wait before this run"
    return [who, others, passedOver ?? ""].filter { !$0.isEmpty }.joined(separator: "; ")
  }
}

/// Waits until `takes` answers true, the one way that any lock of OneGate's is waited for: where it does not at once, a
/// line says what is waited for and who holds it, as the wait begins, each `period`, as soon as a holder is known that was
/// not, and the last how long it took. It is looked at again and again, as a signal that another thread is given ends no
/// flock that this one waits in. `waits` is called once, before the first line, by which a signal is told as one in the wait.
/// Past `end`, where one is given, it is refused, saying how long it waited and who holds it.
private func waitUntilHeld(
  _ what: String, at path: String, until end: ContinuousClock.Instant? = nil,
  sayingEach period: Duration, say: (Line) -> Void,
  waits: () throws -> Void = {}, whoHoldsIt: () throws -> WhoHoldsALock, takes: () throws -> Bool
) throws {
  if try takes() { return }
  let clock = TimeOfAStep.current?.clock ?? { .now }
  let began = clock()
  func waited() -> Duration { clock() - began }
  defer { TimeOfAStep.current?.waited(waited(), for: what) }
  try during("the wait for \(what)") {
    var known = try whoHoldsIt()
    // once it is known that this run is not refused, or the one it would wait for could give way to it
    try waits()
    say(
      .passed(
        "one-gate: waiting for \(what) (\(path)): \(try known.said()). A bound that this run's caller set for it goes "
          + "on meanwhile, this wait counted in it"))
    var next = began + period
    while true {
      try refuseIfInterrupted()
      if try takes() { return }
      let now = try whoHoldsIt()
      if let end, ContinuousClock.now >= end {
        throw Refused(
          "waited \(waited().components.seconds)s for \(what) (\(path)), which is all the time that this wait has: "
            + (try now.said()))
      }
      if clock() >= next {
        say(
          .passed(
            "one-gate: still waiting, for \(waited().components.seconds)s now, for \(what): \(try now.said())"
          ))
        next = clock() + period
      } else if known.holder == nil, now.holder != nil {
        say(.passed("one-gate: waiting for \(what): \(try now.said())"))
      }
      known = now
      usleep(100_000)
    }
  }
  say(.passed("one-gate: waited \(waited().components.seconds)s for \(what), and holds it now"))
}

/// Takes `lock` of the folder at `path`, which guards `what` and beside which no file may stand: so its holder says nowhere
/// who it is, and those that wait stand in no line.
private func takeAFolder(
  _ descriptor: Int32, _ lock: Int32, _ path: String, of what: String,
  sayingEach period: Duration, say: (Line) -> Void
) throws {
  try waitUntilHeld(
    what, at: path, sayingEach: period, say: say,
    whoHoldsIt: {
      WhoHoldsALock(holder: nil, before: 0, passedOver: nil) {
        "what holds it says nowhere who it is: \(named(byLsofOf: path))"
      }
    },
    takes: { try takesAtOnce(descriptor, lock, path, by: "which \(what) is held") })
}

/// How a run of one-gate format holds the folder it writes in, as it comes to it.
package enum FolderHeld: Equatable {
  /// No other run holds it, and none can begin to until the look that is told so has ended.
  case alone
  /// Together with another run, or with one that ended a moment ago.
  case withOthers
  /// Not at all, as the system gives no lock on it, in its words: another run may go on there or not.
  case notAtAll(why: String)
}

/// `work`'s answer, with the folder `repository` held, together with each other run that holds it so. `first` runs before
/// it, told how the folder is held; the wait for another that is in its own `first` is said (`waitUntilHeld`). The folder
/// itself is held, so that no file is added to it, and the kernel lets it go once this process has ended, however it ended.
/// `lock` is `flock`, which a test gives another of.
package func whileWriting<Made>(
  in repository: String, sayingEach period: Duration = .seconds(60),
  lock: CallOfFlock = flock, say: (Line) -> Void,
  first: (FolderHeld) throws -> Void, work: () throws -> Made
) throws -> Made {
  let what = "the folder one-gate format writes in"
  let descriptor = unsafe openUninterrupted(repository, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
  guard descriptor >= 0 else {
    throw Refused(
      "cannot open \(what), \(repository): \(systemsWords()): look at ls -ld \(quotedForTheShell(repository)), as this user has "
        + "to be allowed to read it")
  }
  defer { close(descriptor) }
  let isAlone = lock(descriptor, LOCK_EX | LOCK_NB) == 0
  if !isAlone && errno != EWOULDBLOCK {
    try first(.notAtAll(why: systemsWords()))
    return try work()
  }
  if isAlone { try first(.alone) }
  // where another looks first, this waits for that look alone
  try takeAFolder(descriptor, LOCK_SH, repository, of: what, sayingEach: period, say: say)
  if !isAlone { try first(.withOthers) }
  return try work()
}

// MARK: The files

/// What comes by a lock's `.waiting`.
private let whichAWaitIsSeen = "which a run that gives way sees that another waits"

/// `use` is what comes by it, as a refusal says it after "by". `fix` ends that, after what mends the file itself.
private func opened(_ path: String, by use: String, fix: String = "") throws -> Int32 {
  let descriptor = unsafe openUninterrupted(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
  guard descriptor >= 0 else {
    let why = systemsWords()
    throw Refused(
      "cannot open \(path), by \(use): \(why)\(fix.isEmpty ? ": look at ls -ld \(quotedForTheShell(path)) \(quotedForTheShell(folderHolding(path))), as this user has to be allowed to write it" : fix)"
    )
  }
  return descriptor
}

/// Whether it holds the file by `lock` now, false where another holds it.
private func takesAtOnce(_ descriptor: Int32, _ lock: Int32, _ path: String, by use: String) throws
  -> Bool
{
  if flock(descriptor, lock | LOCK_NB) == 0 { return true }
  guard errno == EWOULDBLOCK else {
    throw Refused(
      "cannot take \(path), by \(use): \(systemsWords()): look at the file system it is on (df \(quotedForTheShell(path))), as one "
        + "that gives no lock (flock), as some mounted over a network do, holds no gate's: use a clone on another"
    )
  }
  return false
}

/// The file at `path`, held together with each other run that waits, so that one that gives way sees it. One that looks
/// whether another waits (`endOnceAnotherWaits`) holds it alone for that moment.
private func heldWithOthers(_ path: String) throws -> Int32 {
  let descriptor = try opened(path, by: whichAWaitIsSeen)
  do {
    while try !takesAtOnce(descriptor, LOCK_SH, path, by: whichAWaitIsSeen) {
      usleep(10_000)
      try refuseIfInterrupted()
    }
  } catch {
    close(descriptor)
    throw error
  }
  return descriptor
}

/// Set by the first of those that end this run by themselves: the thread that watches the checkout, the one that watches the
/// gate's lock, and any that says a line which is lost.
// one-owner: synchronous-caller: each sets it in the block of a Thread or in a line it says, and neither can await anything
private let endsByItself = Atomic(false)

/// Ends this run as a SIGTERM would, its programs and its cleanup with it, so it answers 143 and records no pass. It is
/// done once, and not where a signal has come already, as a second SIGTERM ends the cleanup of the first.
func endThisRun(saying why: Line) {
  if endsByItself.exchange(true, ordering: .sequentiallyConsistent) || interruptingSignal != nil {
    return
  }
  say(why)
  kill(getpid(), SIGTERM)
}

/// Ends this run (`endThisRun`) once another waits for `what`.
private func endOnceAnotherWaits(for what: String, at path: String) throws {
  let descriptor = try opened(path, by: whichAWaitIsSeen)
  Thread.detachNewThread {
    while flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
      flock(descriptor, LOCK_UN)
      sleep(1)
    }
    endThisRun(
      saying: .passed("gate: another run waits for \(what), so this one gives way and ends"))
  }
}
