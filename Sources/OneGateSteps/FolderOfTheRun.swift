import Foundation

/// The temporary folder of one run of this program, made by `inAFolderOfTheRun` and given to all the run starts.
package enum FolderOfTheRun {
  /// Those of the run under way on this thread, none but in the program itself: a test that runs a gate's parts in its own
  /// process has what every other test there makes beside it.
  @TaskLocal static var current: FoldersOfARun?

  /// How each one's name begins, with a character that mkdtemp writes in no name, so that no other program makes one by
  /// chance, and one that a regular expression, a shell and a decoder of web forms each read as itself, as programs write
  /// the path into all three (`postgres://…?host=<the path>`). It is short, as a program makes a socket below, whose path has `bytesOfASocketsPath` at the most.
  static let beginningOfAName = "og-"
  private static let letters = Array(
    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
  private static let lettersOfAName = 6

  static func newName() -> String {
    beginningOfAName
      + String((0..<lettersOfAName).map { _ in letters[Int.random(in: letters.indices)] })
  }

  static func isAName(_ name: String) -> Bool {
    name.hasPrefix(beginningOfAName) && name.count == beginningOfAName.count + lettersOfAName
      && name.dropFirst(beginningOfAName.count).allSatisfy(letters.contains)
  }

  /// The machine's temporary folder where `temporary` is what this process has for its own: the one that a run's folder
  /// stands in, as a run inside a run has its own beside the outer's. It outlives an outer one that is killed, by hours as
  /// the gate of `--unattended` does its supervisor, and the outer's folder goes then with all that is in it. Any other is
  /// taken as it is, as one that a step has named.
  static func machinesFolder(whereItsOwnIs temporary: String) -> String {
    isAName(URL(fileURLWithPath: temporary).lastPathComponent)
      ? folderHolding(temporary) : temporary
  }

  /// The folder in the same temporary folder that holds a file for each run, by a name that says whose it is, as another
  /// program's of the name would have each run refused. On Linux it names the user, as all users have one /tmp; macOS gives
  /// each a temporary folder of its own.
  static var nameOfTheFiles: String {
    #if os(macOS)
      "one-gate-runs"
    #else
      "one-gate-runs-\(getuid())"
    #endif
  }

  /// The bytes a socket's path has room for (`sun_path`, its NUL left out).
  static var bytesOfASocketsPath: Int { MemoryLayout.size(ofValue: sockaddr_un().sun_path) - 1 }
}

/// A run's folder, and which one it was as the run made it, as another may stand there under its name since.
struct FolderOfARun: Sendable {
  let path: String
  let identity: IdentityOfAFolder

  var isThere: Bool {
    var its = stat()
    return unsafe lstat(path, &its) == 0 && IdentityOfAFolder(its) == identity
  }
}

/// The folders of a run, one in each of `PlacesOfARun`.
struct FoldersOfARun: Sendable {
  let temporary: FolderOfARun
  let cache: FolderOfARun?

  var all: [FolderOfARun] { [temporary] + [cache].compactMap { $0 } }

  /// What is told where one of them is gone, or another stands in its place: the system makes the one in the cache folder
  /// again as soon as a program asks for it, and the run would not remove that.
  func gone(after entry: String) -> String? {
    if !temporary.isThere { return isGoneAndNotMadeAgain(temporary.path, after: entry) }
    guard let cache, !cache.isThere else { return nil }
    return
      "the run's folder in the user's cache folder, \(cache.path), is gone after \(entry), and is not made again: "
      + "let a step remove what it made there, and not the folder itself"
  }
}

/// Where a run makes a folder of its name: in the temporary folder first, and on macOS in the user's cache folder too, as the
/// system answers with both by one name (`variableOfTheSystemsFolders`).
struct PlacesOfARun {
  let temporary: String
  /// None where the temporary folder is not the system's, as one that a step or a test names: the system's answers are the
  /// user's own folders then.
  let cache: String?

  var all: [String] { [temporary] + [cache].compactMap { $0 } }

  static func ofThisMachine() -> PlacesOfARun {
    let machines = FolderOfTheRun.machinesFolder(whereItsOwnIs: temporaryFolder())
    #if os(macOS)
      let systems = foldersOfTheSystem()
      if let temporary = systems.temporary, isOneFolder(temporary, machines) {
        return PlacesOfARun(temporary: machines, cache: systems.cache)
      }
    #endif
    return PlacesOfARun(temporary: machines, cache: nil)
  }

  #if os(macOS)
    /// By what stands there, as one of them may be written through a link (`/var` is one).
    private static func isOneFolder(_ path: String, _ other: String) -> Bool {
      let both = [path, other].map { path -> IdentityOfAFolder? in
        var its = stat()
        return unsafe stat(path, &its) == 0 ? IdentityOfAFolder(its) : nil
      }
      return both[0] != nil && both[0] == both[1]
    }
  #endif
}

/// The folder what this process makes for itself goes in: the run's, where a run of this program made one, in this process
/// or in one that started it. TMPDIR is read here, as Foundation asks the system first on macOS, which answers no other
/// folder than one in the user's own.
package func temporaryFolder() -> String {
  guard let given = environmentOfTheGate["TMPDIR"], !given.isEmpty else {
    return FileManager.default.temporaryDirectory.path
  }
  return URL(fileURLWithPath: given).path
}

/// What is told where a run's folder `path` is gone, `after` what, if that is known.
func isGoneAndNotMadeAgain(_ path: String, after entry: String? = nil) -> String {
  "the run's temporary folder \(path) is gone\(entry.map { " after \($0)" } ?? ""), and is not made again: let a step "
    + "remove what it made in $TMPDIR, and not $TMPDIR itself"
}

/// `temporaryFolder()`, there to make something in. One that a run made and that is gone is not made again: nothing would
/// remove it, as its run removes the one it made.
func temporaryFolderThatIsThere() throws -> String {
  let folder = temporaryFolder()
  if FolderOfTheRun.isAName(URL(fileURLWithPath: folder).lastPathComponent) {
    guard FileManager.default.fileExists(atPath: folder) else {
      throw Refused(isGoneAndNotMadeAgain(folder))
    }
  } else {
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
  }
  return folder
}

/// `work`'s answer, with a temporary folder of this run's own, in the machine's, which this process and all it starts have
/// for theirs until it ends; then it is removed, whether a signal ended the work or not, but for what `keep` marked in it.
/// It is called before the process has a second thread, as it sets variables of the environment.
///
/// What runs left that have ended is removed first (`FilesOfTheRuns`). `say` is told of that, and has nothing to tell where
/// there was none; nil for a run whose errors another program may read.
package func inAFolderOfTheRun(
  say: ((_ text: String) -> Void)?, _ work: () -> Int32
) throws -> Int32 {
  let files = try FilesOfTheRuns(in: PlacesOfARun.ofThisMachine())
  defer { close(files.descriptor) }
  let its = try files.newFolder()
  defer { close(its.lock) }
  giveToAllItStarts(
    temporaryFolder: its.folders.temporary.path, isInTheSystems: its.folders.cache != nil)
  files.removeFoldersOfEndedRuns(say: say)
  if let status = interruptedStatus {
    remove(its, of: files, say: say)
    return status
  }
  let status = FolderOfTheRun.$current.withValue(its.folders, operation: work)
  remove(its, of: files, say: say)
  return status
}

private let whatIsRemovedLater = ": the next run of one-gate removes what then can be"
private let whatIsRemovedByWhoHasTheRight =
  ": this is told once, and the first run of one-gate that has that right removes it"

/// Removes this run's folder as it ends.
private func remove(
  _ its: FilesOfTheRuns.Held, of files: FilesOfTheRuns, say: ((String) -> Void)?
) {
  tell(
    of: Result { try files.remove(its.name, its.folders.all.map(\.identity)) }, its, of: files,
    say: say)
}

/// Tells what became of this run's folder, which was to be `removed`. Without `say` that is told in a signal's last line alone,
/// so where no signal came of what macOS guards nothing is told, nor noted as told: the next `one-gate test` tells it.
func tell(
  of removed: Result<FilesOfTheRuns.Removed, any Error>, _ its: FilesOfTheRuns.Held,
  of files: FilesOfTheRuns, say: ((String) -> Void)?
) {
  let folder = its.folders.temporary.path
  func tell(left: String, later: String = "") {
    guard let say else { return tellOfTheEnd(left: left) }
    tellOfWhatIsLeft(left, later: later) { line in
      switch line {
      case .passed(let text), .failed(let text): say(text)
      }
    }
  }
  do {
    switch try removed.get() {
    case .gone: tellOfTheEnd(deleted: "the run's temporary folder \(folder)")
    case .kept: break
    case .another(let paths): tell(left: saidOfOthers(at: paths))
    case .guarded(let why):
      if say == nil, interruptingSignal == nil { return }
      try files.noteAsTold(its.name)
      tell(
        left: "the run's temporary folder \(folder), which cannot be removed whole: \(why)",
        later: whatIsRemovedByWhoHasTheRight)
    }
  } catch {
    tell(
      left: "the run's temporary folder \(folder), which cannot be removed whole: \(error)",
      later: whatIsRemovedLater)
  }
}

/// What is told of folders that have a run's name and are not the ones it made, with the command that removes them, which
/// nothing else does. One that macOS made as a program asked for it has a flag by which root alone can remove it.
private func saidOfOthers(at paths: [String]) -> String {
  let (which, it) =
    paths.count == 1 ? ("which is another folder", "it") : ("which are other folders", "them")
  #if os(macOS)
    let byRoot = ", with sudo before it where the system made \(it), as root alone may then"
  #else
    let byRoot = ""
  #endif
  return
    "\(paths.joined(separator: " and ")), \(which) than the run of that name made, by the device and the inode, as after a "
    + "restart of the machine that numbered its devices anew, or where a program made \(it) again: look into \(it), and "
    + "rm -rf \(paths.map(quotedForTheShell).joined(separator: " ")) removes \(it)\(byRoot)"
}

/// The folder that tells which runs have a folder in the temporary folder of `places`: it has a file for each, under the
/// name of the run's folder, which the run holds by a lock for its life. The kernel lets that go once the process has ended,
/// however it ended. In the file stand the device and the inode of the folder that the run made in each of
/// `places`, a line for one, and that one alone is removed for it. A folder of the name that is another by them may be another
/// program's, or the run's own after a restart that numbered the devices anew: it stays, with the file, by which each
/// `one-gate test` tells of it. Where only what macOS guards is left of the run's own, a line more, `lineOfWhatWasTold`, says
/// that this was told: each later run tries to remove it, and says nothing where it may not either.
///
/// No run waits for another. One that finds the file it made held, or gone from its name, met another that looked for what
/// ended runs left, and takes another name.
struct FilesOfTheRuns {
  /// The folders of a run, and the descriptor of its file, by which a process holds it.
  typealias Held = (name: String, folders: FoldersOfARun, lock: Int32)

  private static let lineOfWhatWasTold = "told"

  let places: PlacesOfARun
  let path: String
  let descriptor: Int32

  /// Makes it where it is not there yet, and refuses one that is a link, or that is not this user's alone: on a machine of
  /// several users another could write there which folders are to be removed.
  init(in places: PlacesOfARun) throws {
    self.places = places
    let temporary = places.temporary
    path = "\(temporary)/\(FolderOfTheRun.nameOfTheFiles)"
    try FileManager.default.createDirectory(atPath: temporary, withIntermediateDirectories: true)
    guard unsafe mkdir(path, 0o700) == 0 || errno == EEXIST else { throw Self.refused(path) }
    descriptor = unsafe openUninterrupted(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard descriptor >= 0 else { throw Self.refused(path) }
    do { try refuseWhereItIsNotThisUsersAlone() } catch {
      close(descriptor)
      throw error
    }
  }

  private func refuseWhereItIsNotThisUsersAlone() throws {
    let its = try status(of: descriptor)
    let refused =
      "this run has no temporary folder of its own, as \(path), which tells what runs there are, is"
    guard its.st_uid == geteuid() else {
      throw Refused(
        "\(refused) the user's of number \(its.st_uid): run the command again with TMPDIR set to a folder of your own"
      )
    }
    guard its.st_mode & 0o777 == 0o700 else {
      throw Refused(
        "\(refused) not open to its user alone (\(String(its.st_mode & 0o777, radix: 8))): chmod 700 "
          + "\(quotedForTheShell(path)), then run the command again")
    }
  }

  private func status(of descriptor: Int32) throws -> stat {
    var its = stat()
    guard unsafe fstat(descriptor, &its) == 0 else { throw Self.refused(path) }
    return its
  }

  private static func refused(_ path: String) -> Refused {
    let why = systemsWords()
    return Refused(
      "this run has no temporary folder of its own, for which it makes \(path): \(why): look at what stands there and at the "
        + "folder it is in with ls -ld, and at the room left there with df -h")
  }

  func newFolder() throws -> Held {
    while true {
      try refuseIfInterrupted()
      let name = FolderOfTheRun.newName()
      let lock = unsafe openatUninterrupted(
        descriptor, name, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
      guard lock >= 0 else {
        if errno == EEXIST { continue }
        throw Self.refused("\(path)/\(name)")
      }
      do {
        if try isHeld(lock, name), let folders = try newFolders(name, toldIn: lock) {
          return (name, folders, lock)
        }
      } catch {
        close(lock)
        throw error
      }
      close(lock)
    }
  }

  /// Nil where the name is another program's folder already. The file is there and held before a folder is, so a run that
  /// is killed between the two, or before it wrote which folders it made, leaves none but empty ones.
  private func newFolders(_ name: String, toldIn file: Int32) throws -> FoldersOfARun? {
    var made: [FolderOfARun] = []
    func undone(_ why: Refused) -> Refused {
      for one in made { unsafe rmdir(one.path) }
      unsafe unlinkat(descriptor, name, 0)
      return why
    }
    for place in places.all {
      let folder = "\(place)/\(name)"
      guard unsafe mkdir(folder, 0o700) == 0 else {
        let isAnothers = errno == EEXIST
        let why = undone(Self.refused(folder))
        if isAnothers { return nil }
        throw why
      }
      var its = stat()
      guard unsafe lstat(folder, &its) == 0 else { throw undone(Self.refused(folder)) }
      made.append(FolderOfARun(path: folder, identity: IdentityOfAFolder(its)))
    }
    let bytes = Array(made.map { "\($0.identity)\n" }.joined().utf8)
    guard unsafe writeUninterrupted(file, bytes, bytes.count) == bytes.count else {
      throw undone(Self.refused("\(path)/\(name)"))
    }
    return FoldersOfARun(temporary: made[0], cache: made.dropFirst().first)
  }

  /// Whether this process holds the file it opened now, and that is the one under its name still.
  private func isHeld(_ file: Int32, _ name: String) throws -> Bool {
    guard flock(file, LOCK_EX | LOCK_NB) == 0 else {
      if errno == EWOULDBLOCK { return false }
      throw Self.refused("\(path)/\(name)")
    }
    var its = stat()
    guard unsafe fstatat(descriptor, name, &its, AT_SYMLINK_NOFOLLOW) == 0 else { return false }
    return IdentityOfAFolder(its) == IdentityOfAFolder(try status(of: file))
  }

  /// What stands at the places of a run's folders once they were to be removed.
  enum Removed: Equatable {
    /// Nothing, and the run's file is gone with them.
    case gone
    /// What a line told its reader to look into (`keep`).
    case kept
    /// Other folders than the run made, at these paths.
    case another([String])
    /// The run's own folder, with what macOS guards alone, and why it is left.
    case guarded(String)
  }

  /// Removes the folders that the run `name` made. It is called by who holds the file. `identities` are of `places`, in their order; with none the run was killed before it wrote them, and what it
  /// made is empty.
  func remove(
    _ name: String, _ identities: [IdentityOfAFolder], beforeTheFirst: @escaping () -> Void = {}
  ) throws -> Removed {
    var isGone = true
    var left: [String] = []
    var others: [String] = []
    var guarded: [String] = []
    if identities.isEmpty {
      for place in places.all { unsafe rmdir("\(place)/\(name)") }
    }
    for (place, identity) in zip(places.all, identities) {
      let path = "\(place)/\(name)"
      do {
        let isRemoved = try removeFolder(
          path, only: identity, givingRightsBack: true, leavingWhatIsKept: true,
          beforeTheFirst: beforeTheFirst)
        if !isRemoved { isGone = false }
      } catch let error as LeftToWhoHasTheRight {
        guarded.append("\(error)")
      } catch { left.append("\(error)") }
      var its = stat()
      if unsafe lstat(path, &its) == 0, IdentityOfAFolder(its) != identity { others.append(path) }
    }
    if !left.isEmpty {
      throw Refused(
        (left + guarded + (others.isEmpty ? [] : [saidOfOthers(at: others)])).joined(
          separator: "; "))
    }
    if !others.isEmpty { return .another(others) }
    if !guarded.isEmpty { return .guarded(guarded.joined(separator: "; ")) }
    guard isGone else { return .kept }
    unsafe unlinkat(descriptor, name, 0)
    return .gone
  }

  /// Has no later run tell again of what macOS guards in the folder of the run `name`. It is called by who holds the file.
  func noteAsTold(_ name: String) throws {
    let file = unsafe openatUninterrupted(
      descriptor, name, O_WRONLY | O_APPEND | O_NOFOLLOW | O_CLOEXEC)
    guard file >= 0 else { throw noteRefused(name) }
    defer { close(file) }
    let bytes = Array("\(Self.lineOfWhatWasTold)\n".utf8)
    guard unsafe writeUninterrupted(file, bytes, bytes.count) == bytes.count else {
      throw noteRefused(name)
    }
  }

  private func noteRefused(_ name: String) -> Refused {
    let why = systemsWords()
    return Refused(
      "macOS guards what is left in it, and \(path)/\(name) cannot be written to say that this was told: \(why)"
    )
  }

  /// Each is held as it is removed and let go before the next, so any number of them can be there. Once a signal has come,
  /// no other is begun. One that holds what a line told its reader to look at stays, and is no news at each run.
  func removeFoldersOfEndedRuns(say: ((String) -> Void)?) {
    let temporary = places.temporary
    let began = ContinuousClock.now
    var (begun, removed) = (0, 0)
    do {
      try eachName(inFolderOf: descriptor) { bytes in
        if interruptingSignal != nil { return false }
        let name = text(ofName: bytes)
        // another program's file there is no run's
        guard FolderOfTheRun.isAName(name) else { return true }
        let file = unsafe openatUninterrupted(
          descriptor, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { return true }
        defer { close(file) }
        let before = begun
        do {
          guard try status(of: file).st_mode & S_IFMT == S_IFREG, try isHeld(file, name) else {
            return true
          }
          let (identities, wasTold) = whatIsSaid(in: file)
          let its = try remove(name, identities) {
            if begun == 0 {
              say?(
                "one-gate: removing the temporary folders of runs that have ended, in \(temporary)"
              )
            }
            begun += 1
          }
          if case .another(let paths) = its { say?("one-gate: left \(saidOfOthers(at: paths))") }
          if case .guarded(let why) = its, !wasTold, let say {
            try noteAsTold(name)
            say(
              "one-gate: the temporary folder \(temporary)/\(name), whose run has ended, cannot be removed whole: \(why)\(whatIsRemovedByWhoHasTheRight)"
            )
          }
          if its == .gone, begun > before { removed += 1 }
        } catch {
          say?(
            "one-gate: the temporary folder \(temporary)/\(name), whose run has ended, cannot be removed whole: \(error)\(whatIsRemovedLater)"
          )
        }
        return true
      }
    } catch {
      say?("one-gate: what ended runs left in \(temporary) is not looked for to the end: \(error)")
    }
    if removed > 0 {
      say?(
        "one-gate: removed \(removed) temporary \(removed == 1 ? "folder" : "folders") of runs that have ended, "
          + "in \(temporary) (\(seconds(since: began))s)")
    }
  }

  /// Which folders the run made, none where it was killed as it wrote them, and whether what macOS guards there was told.
  private func whatIsSaid(in file: Int32) -> (identities: [IdentityOfAFolder], wasTold: Bool) {
    var bytes = [UInt8](repeating: 0, count: 256)
    let length = unsafe readUninterrupted(file, &bytes, bytes.count)
    let told = String(decoding: bytes.prefix(max(length, 0)), as: UTF8.self)
    guard told.last == "\n" else { return ([], false) }
    let lines = told.split(separator: "\n").map(String.init)
    let ofFolders = lines.filter { $0 != Self.lineOfWhatWasTold }
    let each = ofFolders.compactMap { IdentityOfAFolder($0) }
    return (each.count == ofFolders.count ? each : [], ofFolders.count < lines.count)
  }
}
