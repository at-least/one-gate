import Foundation

/// How much of its command a holder says of itself, counted once its keys are told by their kinds.
package let charactersOfAHoldersCommand = 300

/// Who holds a lock of OneGate's, by the words that the holder itself wrote: `FilesOfALock.theHolder()` answers one for as long as it
/// lives and holds the lock, and none after.
struct HolderOfALock: Codable, Equatable, Sendable {
  /// What it does as it writes this, and since when.
  struct Work: Codable, Equatable, Sendable {
    /// `in the step app/unit`, `after the check app/build`.
    let text: String
    let since: Date
    /// The file in which a gate that the holder started says what that one does.
    let inside: String?

    /// What each gate that goes on for the holder says of itself, the one in a container within that of the one that started
    /// it: ` (there, in the run in the container gate-7-a (there, in the step app/unit))`.
    var saidInside: String {
      guard let inside else { return "" }
      return [inside, placeFurtherIn(than: inside)].compactMap { file in
        do throws(NotRead) {
          return try firstLines(ofFile: file).first.map { onOneLineWithoutKeys(String($0)) }
        } catch {
          // who holds the lock is known all the same, and is what the line is for
          return "doing what \(file) says, which was not read, as the system answered \(error.why)"
        }
      }.reversed().reduce("") { " (there, \($1)\($0))" }
    }
  }

  /// As it was typed, with no variable of the environment, each key in it told by its kind, and cut where it is long.
  let command: String
  let process: Int32
  /// The set of numbers that `process` is one of (`numbersOfProcesses`).
  let numbers: String
  /// Why `numbers` is `numbersNotKnown`, nil where it is not.
  var whyNumbersAreNotKnown: String? = nil
  /// The one it is in, each key in its path told by its kind too.
  let folder: String
  /// When it took the lock.
  let since: Date
  let work: Work?
  /// When what it runs while it holds the lock printed last, or began where it has printed nothing; nil where no program's
  /// output is looked at, as for every lock but the turn for a simulator, and in the words of a OneGate that says none.
  var printedAt: Date? = nil

  /// This process, which took the lock at `since`.
  static func thisProcess(
    since: Date, work: Work?, printedAt: Date? = nil, numbersToldIn proc: String = "/proc"
  ) -> HolderOfALock {
    let (command, leavesOut) = cutWithoutKeys(
      onOneLineWithoutKeys(typedInAShell(wordsOfTheGate)),
      to: .firstCharacters(charactersOfAHoldersCommand))
    let numbers: String
    var why: String?
    do throws(NotRead) { numbers = try numbersOfProcesses(toldIn: proc) } catch {
      (numbers, why) = (numbersNotKnown, "as the system answered \(error.why) of \(error.path)")
    }
    return HolderOfALock(
      command: leavesOut ? "\(command) …" : command, process: getpid(), numbers: numbers,
      whyNumbersAreNotKnown: why,
      folder: onOneLineWithoutKeys(folderOfTheGate), since: since,
      work: work, printedAt: printedAt)
  }

  /// Whether its process's number names it here too. Where what this run's numbers are is not read, that is an error, as
  /// "no" would have a run wait for the one that started it.
  func isNumberedAsHere(toldIn proc: String = "/proc") throws(NotRead) -> Bool {
    try numbersOfProcesses(toldIn: proc) == numbers
  }

  /// What stands beside that number, which says nothing outside the container or the sandbox that counts by it.
  /// `proc` is Linux's folder of the processes, and a test's in its place.
  private func ofItsNumber(toldIn proc: String) -> String {
    if numbers == numbersNotKnown {
      let why = whyNumbersAreNotKnown.map { ", \(onOneLineWithoutKeys($0))" } ?? ""
      return " (it may be a number of a container or sandbox of its own\(why))"
    }
    let isNumberedAsHere: Bool
    do throws(NotRead) { isNumberedAsHere = try numbersOfProcesses(toldIn: proc) == numbers } catch
    {
      return
        " (whether it is a number of here or of another container or sandbox is not known, as the system answered "
        + "\(error.why) of \(error.path))"
    }
    return switch numbers {
    case numbersOfTheMachine:
      isNumberedAsHere ? "" : " (a number of the machine's own, and not of this run's sandbox)"
    default:
      isNumberedAsHere
        ? " (a number of the container or sandbox that it and this run are in)"
        : " (a number of the container or sandbox it runs in, and none of here)"
    }
  }

  /// As a line says it at `now`: `since 2026-12-24T07:00:00Z, 90s ago, by one-gate test in /a/folder, process 7; for 12s it
  /// has been in the step app/unit; what it runs has printed nothing for 90s`.
  func said(at now: Date, toldIn proc: String = "/proc") -> String {
    func seconds(_ since: Date) -> String { "\(Int64(max(0, now.timeIntervalSince(since))))s" }
    let does = work.map {
      "; for \(seconds($0.since)) it has been \($0.text)\($0.saidInside)"
    }
    let silent = printedAt.map { "; what it runs has printed nothing for \(seconds($0))" }
    return
      "since \(since.formatted(.iso8601)), \(seconds(since)) ago, by \(command) in \(folder), process "
      + "\(process)\(ofItsNumber(toldIn: proc))\(does ?? "")\(silent ?? "")"
  }
}

/// Where a gate that has ended stood, by the `file` it said its place in: `, as its gate was in the step app/unit`, and what
/// the one that it started itself said. A file that cannot be read is said in that place, as this stands in a refusal that
/// tells more than it.
package func saidOfThePlace(in file: String) -> String {
  let place: String
  do throws(NotRead) {
    guard let text = try textIfThere(ofFile: file) else {
      return ", before its gate said what it was doing"
    }
    place = text
  } catch {
    return ", and what its gate was doing is not known, as \(file) cannot be read: \(error.why)"
  }
  let work = HolderOfALock.Work(text: place, since: Date(), inside: placeFurtherIn(than: file))
  return ", as its gate was \(onOneLineWithoutKeys(place))\(work.saidInside)"
}

/// What a holder writes where `numbersOfProcesses` gave none: whoever reads it is told so (`HolderOfALock.said`).
let numbersNotKnown = "not known"

/// What `numbersOfProcesses` answers outside every container and sandbox: on Linux the kernel gives the machine's first set
/// this name always (PROC_PID_INIT_INO).
private let numbersOfTheMachine: String = {
  #if os(Linux)
    "pid:[4026531836]"
  #else
    "the machine's"
  #endif
}()

/// Names the set that this process's number is one of, as each container and most sandboxes on Linux have a set of their own,
/// and a number of one names another process, or none, in the next. macOS has one for all. One that is not read is an error,
/// as every holder would be told as one of another set.
func numbersOfProcesses(toldIn proc: String = "/proc") throws(NotRead) -> String {
  #if os(Linux)
    let link = "\(proc)/self/ns/pid"
    do { return try FileManager.default.destinationOfSymbolicLink(atPath: link) } catch {
      throw NotRead(path: link, why: systemsWords(of: error), isGone: false)
    }
  #else
    numbersOfTheMachine
  #endif
}

/// The numbers of the process that started this one, of the one that started that, and so on, as far as this process sees
/// them: to the first of its container or sandbox at the most, which is process 1 there and may be a gate, or to one that
/// the system hides from this user. The system's answer for one that started outside of the container is 0, which is no
/// process. `starter` is the one that started this, and `starterOf` says who started another.
func processesAbove(
  from starter: Int32 = getppid(),
  startedBy starterOf: (Int32) throws -> Int32? = { try starter(of: $0) }
) throws -> [Int32] {
  var above: [Int32] = []
  var next = starter
  while next > 0, !above.contains(next) {
    above.append(next)
    guard let starter = try starterOf(next) else { break }
    next = starter
  }
  return above
}

/// The process that started `process`, or that took it over once its starter had ended; nil where `process` has ended, or is
/// another user's that the system hides. On Linux one that is not read for another cause is an error, as nil would tell its
/// reader that no process above it started this one. macOS gives a number of bytes alone, by which the two are not told apart.
/// `proc` is Linux's folder of the processes, and a test's in its place.
func starter(of process: Int32, toldIn proc: String = "/proc") throws -> Int32? {
  #if canImport(Darwin)
    var told = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard unsafe proc_pidinfo(process, PROC_PIDTBSDINFO, 0, &told, size) == size else { return nil }
    return Int32(told.pbi_ppid)
  #else
    // <number> (<name>) <state> <its starter's number> …, and the name may hold a ) and spaces
    let file = "\(proc)/\(process)/stat"
    let told: String
    do {
      told = String(decoding: try bytes(ofFile: file), as: UTF8.self)
    } catch {
      // /proc has no file of one that has ended, or answers ESRCH where it ended since the file was opened; and one mounted
      // with hidepid gives none of another user's
      if [.ENOENT, .ESRCH, .EACCES, .EPERM].contains(systemsCode(of: error)) { return nil }
      throw NotRead(path: file, why: systemsWords(of: error), isGone: false)
    }
    // the words from the ) that closes the name on
    let words = told.lastIndex(of: ")").map { told[$0...].split(separator: " ") } ?? []
    guard words.count > 2, let starter = Int32(words[2]) else {
      throw Refused(
        "\(file) does not say which process started \(process), as the kernel writes it after the name in brackets and a "
          + "letter: look at what stands in the place of /proc here, as a sandbox's may; it reads: \(told)"
      )
    }
    return starter
  #endif
}
