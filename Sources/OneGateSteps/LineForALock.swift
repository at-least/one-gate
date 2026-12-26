import Foundation

/// A lock's file and what stands beside it, all by where links lead, as a sandbox's home may link to the machine's: two
/// that wait for one lock by two paths meet in the same files, and the path that is said is the lock's own.
struct FilesOfALock {
  /// The lock itself, held by `flock`.
  let lock: String
  /// A file that the holder keeps held by `flock` for as long as it holds the lock, with who it is (`HolderOfALock`).
  let holder: String
  /// The folder of those that wait, a file for each (`PlaceInTheLine`).
  let line: String
  /// The file that each waiting run holds together with the others, by which one that gives way sees it.
  let waiting: String

  /// `path` is the lock's, whose file is there.
  init(of path: String) throws {
    guard let real = unsafe realpath(path, nil) else {
      throw Refused(
        "cannot tell where the lock \(path) is: \(systemsWords())")
    }
    defer { unsafe free(real) }
    lock = unsafe String(cString: real)
    let stem = lock.hasSuffix(".lock") ? String(lock.dropLast(".lock".count)) : lock
    (holder, line, waiting) = ("\(stem).holder", "\(stem).line", "\(stem).waiting")
  }

  /// Who holds the lock, by the word of a holder that lives and holds it now; nil where none says so, as in the moment
  /// between its taking the lock and its saying so, or where it is a OneGate from before this file.
  ///
  /// The file is whole wherever it is there, as it comes by a rename (`PlaceInTheLine.becomeTheHolder`), and it is believed
  /// only where it is held once it was read: that of a holder that ended, killed or not, is held by nobody.
  func theHolder() throws -> HolderOfALock? {
    // one of a later version may have another form, and is then one that does not say who it is
    try saidByTheHolder().flatMap { try? JSONDecoder().decode(HolderOfALock.self, from: $0) }
  }

  /// Whether a living process says that it holds the lock, in any form.
  func isSaidToBeHeld() throws -> Bool { try saidByTheHolder() != nil }

  private func saidByTheHolder() throws -> Data? {
    // one that says something new of itself puts another file in the place of this, so each look may find it just let go
    for _ in 0..<100 {
      let descriptor = unsafe openUninterrupted(holder, O_RDONLY | O_CLOEXEC)
      guard descriptor >= 0 else {
        if errno == ENOENT { return nil }
        throw Refused(
          "cannot open \(holder), which says who holds the lock \(lock): \(systemsWords())"
        )
      }
      defer { close(descriptor) }
      let said = try FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        .read(upToCount: 1 << 16)
      if try isHeldByAnother(descriptor, holder) { return said ?? Data() }
      if isStillNamed(holder, descriptor) { return nil }
    }
    return nil
  }
}

/// `flock`, or what a test gives in its place.
package typealias CallOfFlock = (Int32, Int32) -> Int32

/// The place in the line for a lock of a process that wants it, by a file of its own that it holds by `flock`, so that the
/// kernel lets go of the place of one that was killed. The file's name says when it began to want the lock, and whoever did
/// first is given it first. Once it has the lock, the file becomes the one that says who holds it.
///
/// A OneGate from before this makes no such file, and takes the lock whenever it finds it free, before any
/// that waits in the line. That goes with those versions.
struct PlaceInTheLine {
  /// Compared by the machine's clock, which counts from its start for every process alike and is never set, and for two of
  /// one moment by the process's number.
  private struct Beginning {
    let nanoseconds: UInt64
    let process: Int32

    static func now() -> Beginning {
      Beginning(nanoseconds: PlaceInTheLine.nanoseconds(machinesClock()), process: getpid())
    }

    func isBefore(_ other: Beginning) -> Bool {
      (nanoseconds, process) < (other.nanoseconds, other.process)
    }
  }

  private static func machinesClock() -> timespec {
    var now = timespec()
    unsafe clock_gettime(CLOCK_MONOTONIC, &now)
    return now
  }

  private static func nanoseconds(_ time: timespec) -> UInt64 {
    UInt64(max(0, time.tv_sec)) * 1_000_000_000 + UInt64(max(0, time.tv_nsec))
  }

  /// How long after its last look one that waits still has its turn before the later ones. Each looks ten times a second, so
  /// one that has not for as long is stopped, as by Ctrl-Z, which lets go of no lock: it has its turn again once it goes on.
  private static let secondsOfALook: UInt64 = 10

  private let files: FilesOfALock
  private let began: Beginning
  private let path: String
  let descriptor: Int32

  /// At the line's end. `flock` is the system's, which a test gives another of.
  init(for files: FilesOfALock, flock: CallOfFlock = flock) throws {
    self.files = files
    guard unsafe mkdir(files.line, 0o755) == 0 || errno == EEXIST else {
      throw Self.refused(files.line)
    }
    began = .now()
    var tries = 0
    while true {
      try refuseIfInterrupted()
      // never a name that was there before, so that whoever removes a file that nobody holds removes that one alone
      let path = "\(files.line)/\(began.nanoseconds)-\(began.process)-\(tries)"
      tries += 1
      let descriptor = unsafe openUninterrupted(path, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
      guard descriptor >= 0 else {
        // of another thread of this process that began in the same moment
        if errno == EEXIST { continue }
        throw Self.refused(path)
      }
      let isHeld = flock(descriptor, LOCK_EX | LOCK_NB) == 0
      // another that looked at it before it was held took it for one that nobody holds, and removes it
      let wasLookedAt = !isHeld && errno == EWOULDBLOCK
      let refused = isHeld || wasLookedAt ? nil : Self.refused(path, "hold")
      if isHeld, isStillNamed(path, descriptor) {
        (self.path, self.descriptor) = (path, descriptor)
        do { try look() } catch {
          leave()
          throw error
        }
        return
      }
      close(descriptor)
      unsafe unlink(path)
      if let refused { throw refused }
    }
  }

  private static func refused(_ path: String, _ does: String = "make") -> Refused {
    Refused(
      "cannot \(does) \(path), by which a run has its place among those that wait for a lock: \(systemsWords()): where this runs in a sandbox, let it write in the folder of the lock"
    )
  }

  /// Says that this one still looks for the lock, by the time of its file's last change, which is given the machine's clock
  /// and not the date, as that one may be set.
  private func look() throws {
    let now = Self.machinesClock()
    guard unsafe futimens(descriptor, [now, now]) == 0 else { throw Self.refused(path, "touch") }
  }

  /// Whether what holds the file that `its` is of has looked for the lock of late.
  private static func looksStill(_ its: stat) -> Bool {
    #if canImport(Darwin)
      let last = its.st_mtimespec
    #else
      let last = its.st_mtim
    #endif
    return nanoseconds(last) + secondsOfALook * 1_000_000_000 > nanoseconds(machinesClock())
  }

  /// Those that began to wait before one: how many, and the file of the first of them.
  struct Before {
    var count = 0
    var first: String?
    /// The file of the first of those that are passed over, as they look no more.
    var passedOver: String?

    var saidOfThePassedOver: String? {
      passedOver.map {
        "one that began to wait before this run is passed over, as it has not looked for the lock for "
          + "\(secondsOfALook)s or longer, as one that is stopped: \(named(byLsofOf: $0))"
      }
    }
  }

  /// This one's look at who began to wait before it, the living that look too. The file of one that has ended, which nobody
  /// holds, is removed, and that of one that looks no more stays.
  func waitingBefore() throws -> Before {
    try look()
    var before = Before()
    var (first, firstPassedOver) = (began, began)
    for name in try names(inFolder: files.line) {
      let parts = name.split(separator: "-")
      guard parts.count == 3, let nanoseconds = UInt64(parts[0]), let process = Int32(parts[1])
      else { continue }
      let beginning = Beginning(nanoseconds: nanoseconds, process: process)
      guard beginning.isBefore(began) else { continue }
      let path = "\(files.line)/\(name)"
      let descriptor = unsafe openUninterrupted(path, O_RDONLY | O_CLOEXEC)
      guard descriptor >= 0 else {
        // it has the lock now, or gave up
        if errno == ENOENT { continue }
        throw Refused(
          "cannot open \(path), of one that waits for the lock \(files.lock): \(systemsWords())"
        )
      }
      defer { close(descriptor) }
      guard try isHeldByAnother(descriptor, path) else {
        unsafe unlink(path)
        continue
      }
      var its = stat()
      guard unsafe fstat(descriptor, &its) == 0 else {
        throw Refused("cannot tell when \(path) was last changed: \(systemsWords())")
      }
      guard Self.looksStill(its) else {
        // one and the same at each look, whatever the order of the folder's list
        if beginning.isBefore(firstPassedOver) {
          (firstPassedOver, before.passedOver) = (beginning, path)
        }
        continue
      }
      before.count += 1
      if beginning.isBefore(first) { (first, before.first) = (beginning, path) }
    }
    return before
  }

  /// Leaves the line for the place of who holds the lock, which this process does now, with `words` in the file: written
  /// before the file has the name that others read, so nobody finds half of them.
  func becomeTheHolder(saying words: HolderOfALock) throws -> Int32 {
    do {
      try FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        .write(contentsOf: JSONEncoder().encode(words))
      guard unsafe rename(path, files.holder) == 0 else {
        throw Refused(systemsWords())
      }
    } catch {
      leave()
      throw Refused("cannot say in \(files.holder) who holds the lock \(files.lock): \(error)")
    }
    return descriptor
  }

  /// With no lock.
  func leave() {
    unsafe unlink(path)
    letGo(of: descriptor)
  }
}

/// Lets go of what `flock` holds by it, for a program too that another thread's start of it has forked and that has not
/// begun yet, which has the file open as well.
func letGo(of descriptor: Int32) {
  flock(descriptor, LOCK_UN)
  close(descriptor)
}

/// Whether another holds the file for itself alone. Two that ask at once are not in each other's way.
private func isHeldByAnother(_ descriptor: Int32, _ path: String) throws -> Bool {
  if flock(descriptor, LOCK_SH | LOCK_NB) == 0 { return false }
  guard errno == EWOULDBLOCK else {
    throw Refused(
      "cannot tell whether \(path) is held: \(systemsWords())")
  }
  return true
}

/// Whether the file at `path` is the one the descriptor has open.
func isStillNamed(_ path: String, _ descriptor: Int32) -> Bool {
  var held = stat()
  var named = stat()
  return unsafe fstat(descriptor, &held) == 0 && lstat(path, &named) == 0
    && held.st_ino == named.st_ino && held.st_dev == named.st_dev
}

/// The command by which a reader finds which process has the file at `path`.
func named(byLsofOf path: String) -> String { "\(typedInAShell(["lsof", path])) names it" }
