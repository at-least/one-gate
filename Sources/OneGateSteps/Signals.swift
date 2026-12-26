import Foundation
import Synchronization

// MARK: The signal that came

package var interruptedStatus: Int32? { interruptingSignal.map { 128 + $0 } }

private func name(of signal: Int32) -> StaticString {
  switch signal {
  case SIGINT: "SIGINT"
  case SIGTERM: "SIGTERM"
  case SIGHUP: "SIGHUP"
  default: "SIGPIPE"
  }
}

/// Has the gate's lines said of a signal: at the first at once, who sent it and where the gate was, as a second may come
/// before the cleanup is over; `saidWhenSignalled` says the rest.
func reportSignalsByTheGate() { _ = toldByTheGate }

/// When the first signal came, by the clock of `milliseconds`; 0 before that.
// one-owner: signal-handler: the handler of the first signal stores it, for the programs of the cleanup, which are ended by it
private let firstSignalCame = Atomic<Int64>(0)

/// How long ago the first signal came; nil where none has.
package func timeSinceTheSignal() -> Duration? {
  let came = firstSignalCame.load(ordering: .sequentiallyConsistent)
  return came == 0 ? nil : .milliseconds(milliseconds() - came)
}

private let toldByTheGate: Void = {
  // each made here, as making one in the handler would allocate or wait for the thread that makes it
  _ = placeNow()
  _ = placeAtTheSignal
  _ = firstSignalCame
  _ = firstLine
  _ = secondLine
  unsafe setSignalReport(
    SignalReport(
      came: { signal, isFirst, info in
        if isFirst {
          firstSignalCame.store(milliseconds(), ordering: .sequentiallyConsistent)
          placeAtTheSignal.addPlace()
        }
        let line = isFirst ? firstLine : secondLine
        line.add("gate: ")
        line.add(name(of: signal))
        if !isFirst { line.add(" after another signal") }
        unsafe line.addSender(info)
        line.add(placeAtTheSignal)
      },
      programsSignaled: { signal, isFirst in
        // no reader is left to tell of a SIGPIPE
        if signal == SIGPIPE { return }
        let line = isFirst ? firstLine : secondLine
        line.add(
          isFirst
            ? ": the programs of its work that run are asked to end, and what the gate made is deleted; a SIGINT or a SIGTERM after this ends the gate at once\n"
            : ": the programs are killed and the gate ends at once, its cleanup undone: what its steps made may be left\n"
        )
        line.write()
      },
      ended: { program in
        let said = saidOfTheEnd(
          of: "\(program.words) (process \(program.pid)", number: program.pid,
          isKilled: program.isKilled, timeToEnd: program.timeToEnd, leaving: program.mayStillRun)
        tellOfTheEnd(ended: said.ended, left: said.left)
      }))
}()

/// What a signal's last line says of a program that the signal ended, of the number `number`: that it is ended, and of what
/// may still run, `leaving`. `name` is its words with a bracket after them, which is closed here. How long one that was killed
/// had to be over is the library's to know, so no number is told of it.
func saidOfTheEnd(
  of name: String, number: Int32, isKilled: Bool, timeToEnd: Duration,
  leaving mayStillRun: MayStillRun?
) -> (ended: String?, left: String?) {
  let ended =
    name + (isKilled ? ", killed as it still ran \(timeToEnd.inSeconds) after)" : ")")
  guard let mayStillRun else { return (ended, nil) }
  if isKilled,
    mayStillRun.groups.contains(where: { $0.number == number && !$0.isOfAnotherUser })
  {
    var others = mayStillRun
    others.groups.removeAll { $0.number == number }
    let isAll =
      others.groups.isEmpty && others.notKnown == nil && !others.isEndTakenElsewhere
    return (
      nil,
      "\(name), which still runs, or another process of its group, though it was killed)"
        + (isAll ? "" : ". \(others)")
    )
  }
  // the program itself is over, or how it ended is not known: what may run on is of what it started, or as another user
  return (
    mayStillRun.isEndTakenElsewhere ? nil : ended, "what may still run of \(name)): \(mayStillRun)"
  )
}

// MARK: Where the gate is

/// What the gate is doing, or did last, for the handler to read at any moment: never freed, as it may be reading it.
@safe private struct Place {
  let text: UnsafePointer<CChar>
  let since: Int64
  let isOver: Bool
  /// The file that a gate which this one started writes its own place to.
  let inside: UnsafePointer<CChar>?
  /// What leads to the file of the one that gate started, where it did (`placeFurtherIn`).
  let furtherIn: UnsafePointer<CChar>?

  init(text: String, since: Int64, isOver: Bool, inside file: String?) {
    self.since = since
    self.isOver = isOver
    unsafe self.text = copy(onOneLine(text))
    // a path is opened and never told, so it stands whole, whatever its length and whatever it holds
    unsafe inside = file.map { unsafe copy($0) }
    unsafe furtherIn = file.map { unsafe copy(placeFurtherIn(than: $0)) }
  }

  var said: String { unsafe String(cString: text) }
}

/// The address of the newest.
// one-owner: signal-handler: the handler of the first signal reads it for the line that says where the gate is
private let place = Atomic<UInt>(
  kept(Place(text: "its start", since: milliseconds(), isOver: true, inside: nil)))

private func kept(_ new: Place) -> UInt {
  let made = UnsafeMutablePointer<Place>.allocate(capacity: 1)
  unsafe made.initialize(to: new)
  return UInt(bitPattern: made)
}

private func placeNow() -> Place? {
  let address = place.load(ordering: .sequentiallyConsistent)
  return unsafe UnsafePointer<Place>(bitPattern: address)?.pointee
}

/// What is said of an error that ended a run: a refusal's own words, which hold its fix; and an error of the system that
/// no refusal was made for with where the run was, `place`, and that OneGate knows no fix.
package func saidOfAnEnd(by error: any Error, in place: String? = placeNow()?.said) -> String {
  guard error is CocoaError || error is POSIXError else { return "\(error)" }
  return
    "in \(place ?? "its start"), the system gave an error OneGate has no refusal for, so it knows no fix: \(error)"
}

private func copy(_ text: String) -> UnsafePointer<CChar> {
  let bytes = text.utf8CString
  let made = UnsafeMutablePointer<CChar>.allocate(capacity: bytes.count)
  for (at, byte) in bytes.enumerated() { unsafe made[at] = byte }
  return unsafe UnsafePointer(made)
}

/// Runs the work as `what` ("the step app/ui"), which a signal's lines name. What runs inside another names both. After
/// a signal nothing changes it: the cleanup is no place of its own. Nor does what runs beside the thread that says it
/// (`besideTheThreadThatSaysThePlace`).
package func during<Made, Failure: Error>(
  _ what: String, inside file: String? = nil, _ work: () throws(Failure) -> Made
) throws(Failure) -> Made {
  if interruptingSignal != nil || PlaceOfAThread.isSaidByAnother { return try work() }
  let text = PlaceOfAThread.current.map { "\(what) in \($0)" } ?? what
  let its = kept(Place(text: text, since: milliseconds(), isOver: false, inside: file))
  placesUnderWay.withLock {
    $0.append(its)
    stand(at: its)
  }
  defer {
    if interruptingSignal == nil {
      placesUnderWay.withLock {
        $0.removeAll { $0 == its }
        stand(
          at: $0.last
            ?? kept(Place(text: text, since: milliseconds(), isOver: true, inside: nil)))
      }
    }
  }
  let made = PlaceOfAThread.$current.withValue(text) {
    Result { () throws(Failure) in try work() }
  }
  return try made.get()
}

/// What `during` runs on this thread, as its lines name it, with what that is in: threads side by side are each in a place
/// of their own (`CarriedToAThread`).
enum PlaceOfAThread {
  @TaskLocal static var current: String?
  @TaskLocal static var isSaidByAnother = false
}

/// `work`'s answer, on a thread of a run in which another says where the run is, by a place that goes on as long as the
/// threads beside it do: what this one does, as each wait for a lock, is no place of the run, which many such are in at once.
package func besideTheThreadThatSaysThePlace<Made>(_ work: () -> Made) -> Made {
  PlaceOfAThread.$isSaidByAnother.withValue(true, operation: work)
}

/// The addresses of the places that work is under way in, the newest last, which is the one the gate says it is in: where
/// threads each have one, that which began last stands until it ends, and then the newest of the others.
// one-owner: synchronous-caller: what runs in a place is a synchronous closure, on a thread that others stand beside
private let placesUnderWay = Mutex<[UInt]>([])

/// The variable that names the file a gate that another started says its place in, for that one to read: a signal's lines of
/// one in a container may never come out.
package let placeVariable = "ONE_GATE_PLACE"

/// The link beside the place file `file` that leads to the place of the gate that the one of `file` started itself, there
/// for as long as that one runs: a try of `--unattended` starts one in a container, whose step is what goes on.
func placeFurtherIn(than file: String) -> String { "\(file).inside" }

/// Called by one thread at a time, so that the files say what `place` does.
private func stand(at address: UInt) {
  guard let new = unsafe UnsafePointer<Place>(bitPattern: address)?.pointee else { return }
  place.store(address, ordering: .sequentiallyConsistent)
  for why in tellThoseThatWait(work(at: new)) {
    // the run goes on, as it holds the lock all the same
    say(
      .failed(
        "gate: those that wait for a lock of this run are told an earlier place of it: \(why)"))
  }
  if let file = environmentOfTheGate[placeVariable] {
    let link = placeFurtherIn(than: file)
    // before the words change, as it is of those that stand there
    unsafe unlink(link)
    do {
      try Data("\(new.isOver ? "after" : "in") \(new.said)".utf8).write(
        to: URL(fileURLWithPath: file), options: .atomic)
    } catch {
      // the run goes on, as the file is read for what a signal's line tells and judges nothing
      say(
        .failed(
          "gate: \(file), by which the program that started this gate tells where it is, was not written, so that one may "
            + "name an earlier place: \(systemsWords(of: error))"))
    }
    if let inside = unsafe new.inside { unsafe symlink(inside, link) }
  }
}

/// What the gate does now, or did last, as a holder of a lock says it to those that wait.
func workNow() -> HolderOfALock.Work? { placeNow().map(work(at:)) }

private func work(at place: Place) -> HolderOfALock.Work {
  HolderOfALock.Work(
    text: "\(place.isOver ? "after" : "in") \(place.said)",
    since: Date() - Double(milliseconds() - place.since) / 1000,
    inside: unsafe place.inside.map { unsafe String(cString: $0) })
}

private func milliseconds() -> Int64 {
  var now = timespec()
  unsafe clock_gettime(CLOCK_MONOTONIC, &now)
  return Int64(now.tv_sec) * 1000 + Int64(now.tv_nsec) / 1_000_000
}

// MARK: A line put together in the handler

/// Where the gate was when the first signal came, as each line of its end says it: the file it may be read of is gone
/// by the last.
private let placeAtTheSignal = RawLine()
private let firstLine = RawLine()
private let secondLine = RawLine()

/// Put together and written by calls to the system alone: the handler may have interrupted the very thread that holds
/// the lock of an allocation or of the output.
@safe private final class RawLine: Sendable {
  private static let capacity = 3000
  /// Of a command's words, as a compiler's fill pages.
  private static let longestCommand = 300

  /// With room behind the line for what a file holds, which is read there.
  private nonisolated(unsafe) let bytes: UnsafeMutablePointer<UInt8> = .allocate(
    capacity: capacity + longestCommand + 8)
  private nonisolated(unsafe) let count: UnsafeMutablePointer<Int> = .allocate(capacity: 1)
  #if canImport(Darwin)
    /// All the words of a process, which the system gives whole or not at all.
    private static let longestWords = 1 << 20
    private nonisolated(unsafe) let words: UnsafeMutablePointer<UInt8> = .allocate(
      capacity: longestWords)
  #endif

  init() { unsafe count.initialize(to: 0) }

  package var text: String {
    unsafe String(decoding: UnsafeBufferPointer(start: bytes, count: count.pointee), as: UTF8.self)
  }

  private func add(byte: UInt8) {
    guard unsafe count.pointee < Self.capacity else { return }
    unsafe bytes[count.pointee] = byte
    unsafe count.pointee += 1
  }

  func add(_ text: StaticString) {
    for at in 0..<text.utf8CodeUnitCount { unsafe add(byte: text.utf8Start[at]) }
  }

  func add(_ number: Int64) {
    var divisor: Int64 = 1
    while number / divisor >= 10 { divisor *= 10 }
    while divisor > 0 {
      add(byte: UInt8(ascii: "0") + UInt8(number / divisor % 10))
      divisor /= 10
    }
  }

  func add(_ other: RawLine) {
    for at in 0..<(unsafe other.count.pointee) { unsafe add(byte: other.bytes[at]) }
  }

  private func add(from text: UnsafePointer<CChar>) {
    var at = 0
    while unsafe text[at] != 0 {
      unsafe add(byte: UInt8(bitPattern: text[at]))
      at += 1
    }
  }

  /// Each byte no line can hold, and the NUL between two words, as a space.
  private func add(_ from: UnsafePointer<UInt8>, upTo length: Int) {
    var length = length
    while length > 0, unsafe from[length - 1] <= 32 { length -= 1 }
    let isCut = length > Self.longestCommand
    if isCut {
      length = Self.longestCommand
      // not in the middle of a character
      while length > 0, unsafe from[length] & 0xC0 == 0x80 { length -= 1 }
    }
    for at in 0..<length { unsafe add(byte: from[at] < 32 || from[at] == 127 ? 32 : from[at]) }
    if isCut { add(" …") }
  }

  func addSender(_ info: UnsafeMutablePointer<siginfo_t>?) {
    guard let info = unsafe info else { return }
    #if canImport(Darwin)
      let sender = unsafe info.pointee.si_pid
      let user = unsafe info.pointee.si_uid
    #else
      // of the kernel's own, as a terminal's key, the fields hold no process
      let isAProcess = unsafe info.pointee.si_code <= 0
      let sender = unsafe isAProcess ? info.pointee._sifields._kill.si_pid : 0
      let user = unsafe info.pointee._sifields._kill.si_uid
    #endif
    if sender == getpid() {
      add(", which this gate sent itself")
      return
    }
    guard sender > 0 else {
      add(", whose sender the system does not name, as of a key of the terminal")
      return
    }
    add(", sent by process ")
    add(Int64(sender))
    add(" (")
    let before = unsafe count.pointee
    addCommand(of: sender)
    if unsafe count.pointee == before {
      let isGone = kill(sender, 0) == -1 && errno == ESRCH
      add(
        isGone
          ? "gone before its command could be read" : "whose command the system does not give")
    }
    if user != getuid() {
      add(", of the user ")
      add(Int64(user))
    }
    add(")")
  }

  #if canImport(Darwin)
    private func addCommand(of pid: pid_t) {
      var name = (CTL_KERN, KERN_PROCARGS2, pid)
      var size = Self.longestWords
      let isRead = withUnsafeMutablePointer(to: &name) { name in
        unsafe name.withMemoryRebound(to: Int32.self, capacity: 3) { name in
          unsafe sysctl(name, 3, words, &size, nil, 0) == 0
        }
      }
      if isRead, size > 4 {
        // how many words there are, the program's path, NULs, and the words, a NUL after each
        var left = unsafe UnsafeRawPointer(words).loadUnaligned(as: Int32.self)
        var at = 4
        while at < size, unsafe words[at] != 0 { at += 1 }
        while at < size, unsafe words[at] == 0 { at += 1 }
        let from = at
        while at < size, left > 0 {
          if unsafe words[at] == 0 { left -= 1 }
          at += 1
        }
        unsafe add(words + from, upTo: at - from)
        return
      }
      // of another user's the system gives the name alone
      let length = unsafe proc_name(pid, words, 256)
      unsafe add(words, upTo: Int(max(length, 0)))
    }
  #else
    private func addCommand(of pid: pid_t) {
      let before = unsafe count.pointee
      addFile("/cmdline", of: pid)
      // one that has ended and is not yet waited for has its name alone
      if unsafe count.pointee == before { addFile("/comm", of: pid) }
    }

    private func addFile(_ file: StaticString, of pid: pid_t) {
      // the path is put together where the line goes on, and what the file holds is written over it
      let start = unsafe count.pointee
      add("/proc/")
      add(Int64(pid))
      add(file)
      add(byte: 0)
      let path = unsafe bytes + start
      let descriptor = unsafe path.withMemoryRebound(to: CChar.self, capacity: 1) {
        unsafe openUninterrupted($0, O_RDONLY | O_CLOEXEC)
      }
      unsafe count.pointee = start
      guard descriptor >= 0 else { return }
      defer { close(descriptor) }
      let length = unsafe read(descriptor, path, Self.longestCommand + 8)
      unsafe add(path, upTo: max(length, 0))
    }
  #endif

  func addPlace() {
    guard let place = placeNow() else { return }
    add(", ")
    add(max(0, milliseconds() - place.since) / 1000)
    add(place.isOver ? " s after " : " s into ")
    unsafe add(from: place.text)
    guard let file = unsafe place.inside, unsafe beginAPlace(readFrom: file) else { return }
    if let file = unsafe place.furtherIn, unsafe beginAPlace(readFrom: file) { add(")") }
    add(")")
  }

  /// Whether what the file says of a gate stands in the line now, with no bracket after it.
  private func beginAPlace(readFrom file: UnsafePointer<CChar>) -> Bool {
    let descriptor = unsafe openUninterrupted(file, O_RDONLY | O_CLOEXEC)
    guard descriptor >= 0 else { return false }
    defer { close(descriptor) }
    add(" (which was ")
    let length = unsafe read(descriptor, bytes + count.pointee, Self.longestCommand)
    unsafe add(bytes + count.pointee, upTo: max(length, 0))
    return true
  }

  /// To the errors, and not waited for longer than a second, as a reader that reads no more would hold the cleanup.
  func write() {
    var ready = pollfd(fd: STDERR_FILENO, events: Int16(POLLOUT), revents: 0)
    guard unsafe poll(&ready, 1, 1000) == 1 else { return }
    #if canImport(Darwin)
      _ = unsafe Darwin.write(STDERR_FILENO, bytes, count.pointee)
    #else
      _ = unsafe Glibc.write(STDERR_FILENO, bytes, count.pointee)
    #endif
  }
}

// MARK: How it ended

/// What the last line of a gate that a signal ends says it did.
private struct Told {
  var ended: [String] = []
  var deleted: [String] = []
  var left: [String] = []
  /// Steps and parts.
  var recorded: [String] = []
  /// The standard and the gate's own tests, which every run holds first.
  var recordedOfTheGateItself: [String] = []
}

// one-owner: synchronous-caller: what the work of checks and of reviews side by side ended, deleted or left is noted in the blocks of Threads, which the system calls and which can await nothing
private let told = Mutex(Told())

/// Noted by what ends, deletes or leaves something, and said only when a signal ended the gate.
package func tellOfTheEnd(ended: String? = nil, deleted: String? = nil, left: String? = nil) {
  guard interruptingSignal != nil else { return }
  told.withLock {
    if let ended { $0.ended.append(onOneLine(ended)) }
    if let deleted { $0.deleted.append(deleted) }
    if let left { $0.left.append(onOneLine(left)) }
  }
}

/// What a cleanup left: noted for a signal's last line, or, in a run no signal ended, which has none, said at once on a line
/// of its own, with what a later run does of it, `later`, where one does.
package func tellOfWhatIsLeft(_ what: String, later: String = "", say: (Line) -> Void) {
  tellOfTheEnd(left: what)
  if interruptingSignal == nil { say(.failed("gate: left \(what)\(later)")) }
}

/// How much a signal's last line tells of each thing it names, counted once its keys are told by their kinds.
package let charactersOfAThingASignalsLineNames = 600

/// A script among a program's words, or an error, has lines of its own, and may fill pages.
private func onOneLine(_ text: String) -> String {
  let (line, leavesOut) = cutWithoutKeys(
    onOneLineWithoutKeys(text), to: .firstCharacters(charactersOfAThingASignalsLineNames))
  return leavesOut ? "\(line) …" : line
}

/// A pass written down, noted before a signal too: it stands though a signal ends the run after it.
package func tellOfTheRecord(_ what: String, isOfTheGateItself: Bool = false) {
  told.withLock {
    if isOfTheGateItself {
      $0.recordedOfTheGateItself.append(what)
    } else {
      $0.recorded.append(what)
    }
  }
}

/// Whether a call of `saidWhenSignalled` is under way on this thread, which says how a signal ended the whole of it.
enum EndOfASignal {
  @TaskLocal static var isSaidByACaller = false
}

/// Runs a gate's work, which answers its exit status. When a signal ended it, says so last, once all is cleaned up, and
/// answers the status a shell gives that signal's end. Inside another call it runs the work alone, as that one says it
/// once what is around this work is cleaned up too.
package func saidWhenSignalled(say: (Line) -> Void = say, _ work: () -> Int32) -> Int32 {
  if EndOfASignal.isSaidByACaller { return work() }
  reportSignalsByTheGate()
  do { try handleSignals() } catch {
    say(
      .failed("gate: a signal would end it with its cleanup undone, so it does not begin: \(error)")
    )
    return 1
  }
  let status = EndOfASignal.$isSaidByACaller.withValue(true, operation: work)
  // a reader that went once it had what it wanted (one-gate times | head -1) ends no work that was done
  guard let signalled = interruptedStatus, signalled == status || signalled != 128 + SIGPIPE else {
    return status
  }
  sayHowASignalEndedIt(say: say)
  return signalled
}

func sayHowASignalEndedIt(say: (Line) -> Void = say) {
  guard let status = interruptedStatus else { return }
  let all = told.withLock { $0 }
  func list(_ these: [String], none: String) -> String {
    these.isEmpty ? none : these.joined(separator: "; ")
  }
  let itself = all.recordedOfTheGateItself.joined(separator: " and ")
  let recorded =
    list(all.recorded, none: "no step and no part")
    + (itself.isEmpty ? "" : "\(all.recorded.isEmpty ? ", but" : ";") before the signal \(itself)")
  say(
    .failed(
      "gate: ended by \(name(of: status - 128)), exit status \(status)\(placeAtTheSignal.text). "
        + "Ended: \(list(all.ended, none: "no program, as none ran")). "
        + "Deleted: \(list(all.deleted, none: "no simulator, container, part's folder or package half installed")). "
        + "Left: \(list(all.left, none: "nothing it knows of")). "
        + "Recorded as passed: \(recorded)."))
}
