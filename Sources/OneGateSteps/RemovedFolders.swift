import Foundation

/// What a folder's name has after it in the name of an empty folder beside it, by which it stays: it was told of as one
/// that holds something to read, or that is to be deleted by hand.
package let markOfWhatStays = ".one-gate-keeps"

/// Has `folder` stay where the run's folder that it is in, or one around that, is removed, at the run's end and by a
/// later run (`removeFolder`): for one that a line tells its reader to look into. It goes with that folder once it is deleted
/// itself. An empty folder is its mark, as that can be made with no file left to open. Answers what that line says at its
/// end where the mark cannot be made, else nothing.
func keep(_ folder: String) -> String {
  if unsafe mkdir("\(folder)\(markOfWhatStays)", 0o700) == 0 || errno == EEXIST { return "" }
  return
    "; it goes as the run ends, as it cannot be marked as one that stays: \(systemsWords())"
}

/// Which folder one is, whatever its name: no other on the machine has both while it is there.
struct IdentityOfAFolder: Equatable, Sendable, CustomStringConvertible {
  private let device: UInt64
  private let inode: UInt64

  init(_ its: stat) {
    device = UInt64(truncatingIfNeeded: its.st_dev)
    inode = UInt64(its.st_ino)
  }

  /// Read back from its `description`.
  init?(_ text: String) {
    let numbers = text.split(whereSeparator: \.isWhitespace).map { UInt64($0) }
    guard numbers.count == 2, let device = numbers[0], let inode = numbers[1] else { return nil }
    self.device = device
    self.inode = inode
  }

  var description: String { "\(device) \(inode)" }
}

/// Removes `folder` with all it holds, and refuses, naming the first of them, where anything of it is left: each name in it
/// is looked at, whatever stays before it, and where one could not be, the refusal says so. How the rest is removed, by which
/// command where one is safe, is said by the refusal alone (`LeftByARemoval`), as it hangs on what stands there: whoever
/// tells of it adds no command. One that is gone is removed. `leavingWhatIsKept` is for the folder of a run: what `keep` marked stays, with the folders around it,
/// and is no refusal. A folder of one call or one part goes with what is marked in it, as whoever made it read what was told.
///
/// What goes is the folder's own alone: each name is removed out of the folder that holds it, which is held open, so no
/// link is followed, the one a program puts in a folder's place meanwhile neither; and a mount in it is left with all it
/// holds, one of a folder of the same disk too. `givingRightsBack` is for a folder in which a program may have taken this
/// user's own right to a folder away, as Go's modules are and as a reviewer may: of a folder of its own, no mount and no
/// link, it gives that back.
///
/// Where all that is left is what macOS guards, the refusal is a `LeftToWhoHasTheRight`.
///
/// With `only` it is removed where it is that one, and else the one that is meant is gone.
///
/// It starts no program and waits for none, so a signal neither ends it nor keeps it from its start. `beforeTheFirst` is
/// called as it comes to the first thing it removes, and `whichRead` with how many names it read in all, one that it read
/// twice counted twice. Answers whether the folder is gone, which it is but where something was
/// kept.
@discardableResult
func removeFolder(
  _ folder: String, only identity: IdentityOfAFolder? = nil, givingRightsBack: Bool = false,
  leavingWhatIsKept: Bool = false,
  beforeTheFirst: @escaping () -> Void = {}, whichRead: (_ names: Int) -> Void = { _ in }
) throws -> Bool {
  let holding = folderHolding(folder)
  let parent = unsafe openUninterrupted(holding, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
  guard parent >= 0 else {
    if errno == ENOENT { return true }
    throw Refused("\(holding), which holds it, cannot be opened: \(systemsWords())")
  }
  defer { close(parent) }
  var removal = Removal(
    givesRightsBack: givingRightsBack, leavesWhatIsKept: leavingWhatIsKept,
    mount: try mount(of: parent), beforeTheFirst: beforeTheFirst)
  let name = Array(URL(fileURLWithPath: folder).lastPathComponent.utf8CString)
  let isGone = removal.remove(name, only: identity, in: parent, at: folder)
  whichRead(removal.namesRead)
  if isGone || removal.left.count == 0 { return isGone }
  if removal.left.isGuardedAlone {
    throw LeftToWhoHasTheRight(description: removal.left.said(of: folder))
  }
  throw Refused(removal.left.said(of: folder))
}

/// A call that the system refused as this user has no right to it, in its words after what was asked.
struct DeniedByTheSystem: Error, CustomStringConvertible {
  let description: String

  /// Of the call that has just failed: any other failure is a `Refused` in the same words.
  static func orRefused(_ beginning: String = "") -> any Error {
    let isDenied = errno == EACCES || errno == EPERM
    let words = beginning + systemsWords()
    return isDenied ? DeniedByTheSystem(description: words) : Refused(words)
  }
}

/// All that the removal of a folder left is what macOS guards (`isGuardedByMacOS`), which a program with the right to it
/// removes later.
struct LeftToWhoHasTheRight: Error, CustomStringConvertible {
  let description: String
}

#if os(macOS)
  /// Whether the call that has just failed on the folder `name` was refused by a guard of the system's, not by the folder's
  /// rights, which are told by EACCES. macOS 27 lets a program list or remove `TemporaryItems` in the user's temporary folder,
  /// or in a folder there, where it has Full Disk Access, or the program that answers for it has: others are refused both,
  /// the one that made it too. Foundation makes one for each file it writes whole or replaces, and leaves it empty.
  private func isGuardedByMacOS(_ name: [CChar], refusedBy code: Int32) -> Bool {
    code == EPERM && text(ofName: name).lowercased() == "temporaryitems"
  }
#endif

/// What the removal of a folder left, of which so many are named, the mounts first, and how the rest is removed. That is
/// said here alone, by what the removal knows: a command that takes the whole folder is given only where all in it was
/// looked at and nothing in it is to stay.
struct LeftByARemoval {
  static let named = 10

  private(set) var count = 0
  private var mounts: [String] = []
  private var others: [String] = []
  private var guarded = 0
  /// What stays by its mark (`keep`), which is none of what is left.
  private var kept: [String] = []
  private var countOfTheKept = 0
  /// Whether something is left that another user made or that stands in another's folder, as root alone, or that user, can
  /// remove it.
  private var isAnotherUsersInPart = false
  /// Whether something is left for the rights that this user's own folder lacks.
  private var lacksRightsInPart = false
  /// Whether it is not known of a folder that all in it was looked at, so a mount may stand there that is not told of.
  private var isNotAllSeen = false

  mutating func add(mount path: String) {
    count += 1
    if mounts.count < Self.named {
      mounts.append(
        "\(path): a mount, of which nothing is removed: umount \(quotedForTheShell(path))")
    }
  }

  mutating func add(kept path: String) {
    countOfTheKept += 1
    if kept.count < Self.named { kept.append(path) }
  }

  /// Of one that the system calls busy: it is named among the mounts, as the command that removes the rest at once would
  /// remove what is mounted there, if it is one. What stands in it was not looked at, so no such command is given beside it.
  mutating func add(
    perhapsAMount path: String, because error: any Error, whetherIsNotKnown unknown: any Error
  ) {
    count += 1
    isNotAllSeen = true
    if mounts.count < Self.named {
      let place = quotedForTheShell(path)
      mounts.append(
        "\(path): \(error), and whether it is a mount is not known, as \(unknown): where findmnt \(place) (on macOS "
          + "mount) names it, umount \(place)")
    }
  }

  /// Its owner is named where that is another user and the system denied it, as a program that ran as root in a container
  /// leaves files, and else that of the folder it is in, `holder`, where that is another; any other error is no fault of
  /// that user's.
  mutating func add(
    _ path: String, because error: any Error, of owner: uid_t, in holder: uid_t = geteuid()
  ) {
    count += 1
    var why = "\(error)"
    if error is DeniedByTheSystem {
      if owner != geteuid() {
        isAnotherUsersInPart = true
        why += ", as it is the user's of number \(owner)"
      } else if holder != geteuid() {
        isAnotherUsersInPart = true
        why += ", as the folder it is in is the user's of number \(holder)"
      } else {
        lacksRightsInPart = true
      }
    }
    if others.count < Self.named { others.append("\(path): \(why)") }
  }

  /// As the other, of one in which something may stand that was not looked at.
  mutating func add(notAllSeen path: String, because error: any Error, of owner: uid_t) {
    isNotAllSeen = true
    add(path, because: error, of: owner)
  }

  mutating func add(guarded path: String, because error: any Error) {
    guarded += 1
    add(
      notAllSeen: path,
      because: Refused(
        "\(error), as macOS lets only a program with Full Disk Access, its own or that of the program it was started by, "
          + "list or remove this folder, which Foundation makes to write a file whole"),
      of: geteuid())
  }

  var isGuardedAlone: Bool { count > 0 && guarded == count }

  func said(of folder: String) -> String {
    let told = (mounts + others).prefix(Self.named)
    let left =
      told.joined(separator: "; ") + (count > told.count ? "; and \(count - told.count) more" : "")
    return isGuardedAlone ? left : "\(left); \(howTheRestIsRemoved(from: folder))"
  }

  private func howTheRestIsRemoved(from folder: String) -> String {
    let its = quotedForTheShell(folder)
    if isNotAllSeen {
      return
        "not all that stands in \(its) could be looked at, so something may be mounted in it that is not named here: run "
        + "mount, umount each path below \(its) that it prints, and only then remove what is left there, with root's rights "
        + "where it is another user's\(countOfTheKept > 0 ? ", but \(whatStays)" : "")"
    }
    if countOfTheKept > 0 {
      return
        "remove each of these by itself once nothing is mounted in it, with root's rights where it is another user's, and not "
        + "the whole of \(its), as that holds \(whatStays)"
    }
    // one command for the whole of it, as a container may have left any number of files
    let command =
      isAnotherUsersInPart
      ? "sudo rm -rf \(its)"
      : lacksRightsInPart ? "chmod -R u+rwX \(its) && rm -rf \(its)" : "rm -rf \(its)"
    // the condition first, as a line that is cut would else end in the command alone
    return "once nothing is mounted in it, \(command) removes it"
  }

  private var whatStays: String {
    let more = countOfTheKept > kept.count ? " and \(countOfTheKept - kept.count) more" : ""
    return
      "\(kept.joined(separator: " "))\(more), which an earlier line told its reader to look into, or to delete, by hand"
  }
}

/// Tells the mount that what the descriptor is of stands in from every other: by its number on Linux, as a folder bound
/// into another (`mount --bind`) is of the same device, and by the device on macOS, which binds none.
private func mount(of descriptor: Int32) throws -> UInt64 {
  #if os(Linux)
    let file = "/proc/self/fdinfo/\(descriptor)"
    let information = unsafe openUninterrupted(file, O_RDONLY | O_CLOEXEC)
    guard information >= 0 else {
      throw Refused("\(file), which tells its mount, cannot be opened: \(systemsWords())")
    }
    defer { close(information) }
    // pos, flags, mnt_id and ino, a line each
    var bytes = [UInt8](repeating: 0, count: 512)
    let length = unsafe readUninterrupted(information, &bytes, bytes.count)
    let said = String(decoding: bytes.prefix(max(length, 0)), as: UTF8.self)
    guard let line = said.split(separator: "\n").first(where: { $0.hasPrefix("mnt_id:") }),
      let number = UInt64(line.dropFirst("mnt_id:".count).trimmingCharacters(in: .whitespaces))
    else { throw Refused("\(file) names no mount: \(said)") }
    return number
  #else
    var its = stat()
    guard unsafe fstat(descriptor, &its) == 0 else {
      throw Refused("the device it is on cannot be told: \(systemsWords())")
    }
    return UInt64(bitPattern: Int64(its.st_dev))
  #endif
}

/// Gives `look` each name in the folder that the descriptor is of, as the system has it, with the NUL at its end, until it
/// answers false. A name need be no UTF-8.
func eachName(inFolderOf descriptor: Int32, _ look: (_ name: [CChar]) -> Bool) throws {
  let names = try NamesBeingRead(inFolderOf: descriptor)
  while let name = try names.next() {
    if !look(name) { return }
  }
}

/// As `eachName(inFolderOf:)`, by a descriptor of the folder that nothing was read of, which it closes. It asks for the right
/// to read the folder alone, where the other asks for that to look into it too.
func eachName(closing own: Int32, _ look: (_ name: [CChar]) -> Bool) throws {
  let names = try NamesBeingRead(closing: own)
  while let name = try names.next() {
    if !look(name) { return }
  }
}

/// The names in a folder, read one after another. The reading ends, and its descriptor is closed, as this is let go of.
@safe private struct NamesBeingRead: ~Copyable {
  #if os(Linux)
    private let listing: OpaquePointer
  #else
    private let listing: UnsafeMutablePointer<DIR>
  #endif
  private let toItsName: Int

  /// By a descriptor of the folder that nothing was read of, which is closed with this, and where it throws.
  init(closing own: Int32) throws {
    guard let toItsName = MemoryLayout<dirent>.offset(of: \dirent.d_name) else {
      close(own)
      throw Refused("it cannot be listed, as Swift gives no place of a name in an entry (dirent)")
    }
    guard let listing = unsafe fdopendir(own) else {
      let why = systemsWords()
      close(own)
      throw Refused("it cannot be listed: \(why)")
    }
    self.toItsName = toItsName
    unsafe self.listing = listing
  }

  /// By a description of its own, which begins at the first name.
  init(inFolderOf descriptor: Int32) throws {
    let own = unsafe openatUninterrupted(descriptor, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    guard own >= 0 else { throw DeniedByTheSystem.orRefused("it cannot be opened: ") }
    try self.init(closing: own)
  }

  /// As the system has it, with the NUL at its end; nil once all were read.
  func next() throws -> [CChar]? {
    while true {
      errno = 0
      guard let entry = unsafe readdir(listing) else {
        if errno != 0 { throw Refused("it cannot be listed to its end: \(systemsWords())") }
        return nil
      }
      // read where it stands: a copy of the entry would read past the end of a short one
      let start = unsafe UnsafeRawPointer(entry) + toItsName
      let text = unsafe start.assumingMemoryBound(to: CChar.self)
      let name = unsafe Array(UnsafeBufferPointer(start: text, count: strlen(text) + 1))
      if name != [46, 0] && name != [46, 46, 0] { return name }
    }
  }

  deinit { unsafe closedir(listing) }
}

/// A name as `eachName` gives it, as text.
func text(ofName name: [CChar]) -> String {
  String(decoding: name.dropLast().map(UInt8.init(bitPattern:)), as: UTF8.self)
}

#if os(Linux)
  /// O_PATH, which Swift's Glibc does not have: of a folder this user may not read too.
  private let openedForItsPlaceAlone: Int32 = 0o10000000
#else
  /// O_SEARCH, a macro of two others that Swift may not take: of a folder this user may not read too, where it may look up
  /// a name in it.
  private let openedToBeSearchedAlone: Int32 = 0x4000_0000 | O_DIRECTORY
#endif

/// Names by their number and a sum that is the same in whatever order they come, by which two readings of a folder are
/// compared with none of its names in memory.
private struct SumOfNames: Equatable {
  private(set) var count = 0
  private var sum = 0

  mutating func add(_ name: [CChar]) {
    count += 1
    sum &+= name.hashValue
  }
}

/// A folder that a removal is in: opened, and read up to one of its names.
///
/// It is a class, which alone may stand in an Array and close its descriptor as it is let go of: an Array takes nothing that
/// is `~Copyable`. So the descriptor is open for as long as the folder is in the list, or is judged once it is out of it, and
/// nothing closes it by hand. Closed sooner, its number might be another folder's by then, in which names would be removed.
private final class FolderBeingRemoved {
  let descriptor: Int32
  let name: [CChar]
  let its: stat
  /// What the removal had left before it went into this one, from which each reading of it tells anew.
  let leftBefore: LeftByARemoval
  /// The reading under way, nil once it has given its last name or has failed: so its descriptor is free for what asks for
  /// one then, the look at what stayed and the next reading, in a removal at the limit of descriptors too.
  private var names: NamesBeingRead?
  /// What became of the names that the reading gave.
  private(set) var stayed = SumOfNames()
  private(set) var gone = 0
  /// How many names the reading before this one gave, nil in the first.
  private(set) var readBefore: Int?

  /// By a descriptor of the folder, which is closed with this, and where it throws.
  init(closing descriptor: Int32, name: [CChar], its: stat, leftBefore: LeftByARemoval) throws {
    self.descriptor = descriptor
    self.name = name
    self.its = its
    self.leftBefore = leftBefore
    // from here on all of it is there, so that a throw closes the descriptor as it is let go of
    names = nil
    names = try NamesBeingRead(inFolderOf: descriptor)
  }

  deinit { close(descriptor) }

  /// The next name of the reading, which has ended where there is none, and where it throws.
  func next() throws -> [CChar]? {
    do {
      if let name = try names?.next() { return name }
    } catch {
      names = nil
      throw error
    }
    names = nil
    return nil
  }

  func add(_ name: [CChar], isGone: Bool) {
    if isGone { gone += 1 } else { stayed.add(name) }
  }

  /// Once the reading before, of so many names, has ended.
  func readAnew(after read: Int) throws {
    names = try NamesBeingRead(inFolderOf: descriptor)
    (stayed, gone, readBefore) = (SumOfNames(), 0, read)
  }
}

struct Removal {
  /// How many folders deep it goes, as it holds two descriptors of each that it is in, the folder's and that of its
  /// reading: one that stands deeper is left, and told of as one not looked into.
  ///
  /// The limit of descriptors may end it sooner. Of 256, which macOS gives a program started from a shell as a rule
  /// (`ulimit -n`), it goes some 120 folders deep; a gate raises its own to the hard limit as it begins (`raiseOpenFiles`).
  /// Where none is left, the folder that cannot be opened is left and told of as one not looked into, with the system's
  /// words (Too many open files), and all beside it and above it is gone through as ever, as each folder that it comes out
  /// of gives its two back. Until then another thread of the process can open nothing either.
  static let deepest = 1000

  let givesRightsBack: Bool
  let leavesWhatIsKept: Bool
  let mount: UInt64
  let beforeTheFirst: () -> Void
  private var hasBegun = false
  private(set) var left = LeftByARemoval()
  private(set) var namesRead = 0
  /// The folders it is in now, each in the one before it.
  private var folders: [FolderBeingRemoved] = []
  /// The path of what it was given to remove, which every other begins with.
  private var root = ""

  init(
    givesRightsBack: Bool, leavesWhatIsKept: Bool, mount: UInt64,
    beforeTheFirst: @escaping () -> Void
  ) {
    self.givesRightsBack = givesRightsBack
    self.leavesWhatIsKept = leavesWhatIsKept
    self.mount = mount
    self.beforeTheFirst = beforeTheFirst
  }

  /// The path of `name`, which stands in the folder that it is in now.
  private func path(of name: [CChar]) -> String {
    if folders.isEmpty { return root }
    return ([root] + folders.dropFirst().map { text(ofName: $0.name) } + [text(ofName: name)])
      .joined(separator: "/")
  }

  /// Whether the call removed the name, or another had: else `errno` says why not.
  private mutating func isUnlinked(_ name: [CChar], in parent: Int32, flags: Int32) -> Bool {
    if !hasBegun {
      hasBegun = true
      beforeTheFirst()
    }
    return unsafe unlinkat(parent, name, flags) == 0 || errno == ENOENT
  }

  /// Tells of one that `isUnlinked` has just failed at, and answers that it is not gone.
  private mutating func leaveAsNotUnlinked(
    _ name: [CChar], _ its: stat, in parent: Int32
  ) -> Bool {
    let code = errno
    let error = DeniedByTheSystem.orRefused()
    // not before errno is read, which the making of a text may change
    let path = path(of: name)
    // a file may be a mount, as one that docker gives a container is, and a folder may have become one since
    if code == EBUSY {
      do {
        if try isAMount(name, in: parent) { return leave(mount: path) }
      } catch let unknown {
        left.add(perhapsAMount: path, because: error, whetherIsNotKnown: unknown)
        return false
      }
    }
    if [ENOTEMPTY, EEXIST].contains(code) { return leaveAsNamesCame(to: path, its) }
    // what holds it may be a mount that cannot be told, and a folder may have taken a file's place
    if [EBUSY, EISDIR].contains(code) {
      return leave(notAllSeen: path, because: error, of: its.st_uid)
    }
    var holder = stat()
    let isKnown = unsafe fstat(parent, &holder) == 0
    left.add(path, because: error, of: its.st_uid, in: isKnown ? holder.st_uid : geteuid())
    return false
  }

  private mutating func leaveAsNamesCame(to path: String, _ its: stat) -> Bool {
    leave(
      notAllSeen: path,
      because: Refused(
        "names came to it as often as it was read: end what still writes there, which lsof +D "
          + "\(quotedForTheShell(path)) names"), of: its.st_uid)
  }

  private mutating func leave(
    notAllSeen path: String, because error: any Error, of owner: uid_t
  ) -> Bool {
    left.add(notAllSeen: path, because: error, of: owner)
    return false
  }

  private mutating func leave(mount path: String) -> Bool {
    left.add(mount: path)
    return false
  }

  /// Whether `name`, in the folder that `parent` is of, is gone after it. What stays by its mark is none that is left.
  ///
  /// The folders it is in stand in a list of its own, and no function here calls itself, so it takes no more of the stack
  /// the deeper it goes: macOS gives each thread but the main one 512 KiB.
  mutating func remove(
    _ name: [CChar], only identity: IdentityOfAFolder? = nil, in parent: Int32, at path: String
  ) -> Bool {
    root = path
    if let isGone = isGoneUnlessGoneInto(name, only: identity, in: parent) { return isGone }
    while true {
      let innermost = folders.count - 1
      let next = Result { try folders[innermost].next() }
      if case .success(let name?) = next {
        namesRead += 1
        if let isGone = isGoneUnlessGoneInto(name, in: folders[innermost].descriptor) {
          folders[innermost].add(name, isGone: isGone)
        }
        continue
      }
      // it is out of the folder from here on, so what is told of that stands in the one around it
      let folder = folders.removeLast()
      var isGone = false
      do {
        _ = try next.get()
        switch try afterAReading(of: folder, in: folders.last?.descriptor ?? parent) {
        case .isGone: isGone = true
        case .stays: break
        case .isToBeReadAgain(let read):
          left = folder.leftBefore
          try folder.readAnew(after: read)
          folders.append(folder)
          continue
        }
      } catch {
        isGone = leave(
          notAllSeen: self.path(of: folder.name), because: error, of: folder.its.st_uid)
      }
      if folders.isEmpty { return isGone }
      folders[folders.count - 1].add(folder.name, isGone: isGone)
    }
  }

  /// Removes `name` where that is no folder. Answers whether it is gone, and nil where it is a folder that is gone into,
  /// the last of `folders` then.
  private mutating func isGoneUnlessGoneInto(
    _ name: [CChar], only identity: IdentityOfAFolder? = nil, in parent: Int32
  ) -> Bool? {
    var its = stat()
    guard unsafe fstatat(parent, name, &its, AT_SYMLINK_NOFOLLOW) == 0 else {
      if errno == ENOENT { return true }
      let error = Refused(systemsWords())
      // whose it is cannot be told
      return leave(notAllSeen: path(of: name), because: error, of: geteuid())
    }
    if let identity, identity != IdentityOfAFolder(its) { return true }
    guard its.st_mode & S_IFMT == S_IFDIR else {
      return isUnlinked(name, in: parent, flags: 0) || leaveAsNotUnlinked(name, its, in: parent)
    }
    if leavesWhatIsKept, let mark = mark(of: name, in: parent) {
      if case .itHasOne = mark { left.add(kept: path(of: name)) }
      return false
    }
    guard folders.count < Self.deepest else {
      return leave(
        notAllSeen: path(of: name),
        because: Refused(
          "it stands \(folders.count) folders deep, and none deeper is looked into"),
        of: its.st_uid)
    }
    do {
      switch try opened(name, its, in: parent) {
      case .none: return true
      case .aMount: return leave(mount: path(of: name))
      case .guarded(let error):
        left.add(guarded: path(of: name), because: error)
        return false
      case .folder(let descriptor):
        folders.append(
          try FolderBeingRemoved(closing: descriptor, name: name, its: its, leftBefore: left))
        return nil
      }
    } catch { return leave(notAllSeen: path(of: name), because: error, of: its.st_uid) }
  }

  private enum AfterAReading {
    case isGone
    case stays
    case isToBeReadAgain(after: Int)
  }

  /// Removes `folder`, which stands in the one that `parent` is of, where all that was read in it is gone. Each name was
  /// removed as it was read, so none is held, however many there are.
  ///
  /// A file system may pass over names as others are removed meanwhile, and names may come. So where something is still there
  /// though all that was read is gone, or where the names there are not those that stayed, the whole is gone through again
  /// and told anew: until nothing is left, or what is there is what was looked at, or a reading found no fewer names than the
  /// one before. Where nothing was removed, one reading was enough. So where all goes and where all stays each name is read
  /// once, and one that stays beside others that go twice. A name that comes as those that stayed are read the last time may
  /// be told by nothing; it stays with them, and goes when they do.
  private mutating func afterAReading(
    of folder: FolderBeingRemoved, in parent: Int32
  ) throws -> AfterAReading {
    let read = folder.gone + folder.stayed.count
    let isTheLast = folder.readBefore.map { read >= $0 } ?? false
    if folder.stayed.count == 0 {
      if isUnlinked(folder.name, in: parent, flags: AT_REMOVEDIR) { return .isGone }
      if isTheLast || ![ENOTEMPTY, EEXIST].contains(errno) {
        _ = leaveAsNotUnlinked(folder.name, folder.its, in: parent)
        return .stays
      }
    } else {
      if folder.gone == 0 { return .stays }
      var there = SumOfNames()
      try eachName(inFolderOf: folder.descriptor) { name in
        namesRead += 1
        there.add(name)
        return true
      }
      if there == folder.stayed { return .stays }
      if isTheLast {
        _ = leaveAsNamesCame(to: path(of: folder.name), folder.its)
        return .stays
      }
    }
    return .isToBeReadAgain(after: read)
  }

  private enum Mark { case itHasOne, itIsOne }

  /// How a folder that stays is known: it has a mark, or is the mark of one that is there.
  private func mark(of name: [CChar], in parent: Int32) -> Mark? {
    func isThere(_ name: [CChar]) -> Bool {
      var its = stat()
      return unsafe fstatat(parent, name, &its, AT_SYMLINK_NOFOLLOW) == 0
    }
    let mark = Array(markOfWhatStays.utf8CString)
    // each ends with a NUL
    let bytes = name.dropLast()
    if bytes.count >= mark.count, bytes.suffix(mark.count - 1).elementsEqual(mark.dropLast()) {
      return isThere(bytes.dropLast(mark.count - 1) + [0]) ? .itIsOne : nil
    }
    return isThere(bytes + mark) ? .itHasOne : nil
  }

  private enum Opened {
    case folder(Int32)
    case aMount
    /// By macOS, whose answer it is.
    case guarded(any Error)
    case none
  }

  /// The folder that `its` tells of, opened to be read, its rights given back where they are to be. What is judged is what is
  /// changed and read: neither a mount nor another folder that takes its place meanwhile is changed.
  private func opened(_ name: [CChar], _ its: stat, in parent: Int32) throws -> Opened {
    let rightsAreGivenBack = givesRightsBack && its.st_mode & 0o700 != 0o700
    let another = Refused("another took its place as it was to be removed")
    #if os(Linux)
      // its place alone is opened by its name, which asks for no right to it, and the rest goes by that descriptor
      let place = unsafe openatUninterrupted(
        parent, name, openedForItsPlaceAlone | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
      guard place >= 0 else {
        if errno == ENOENT { return .none }
        throw DeniedByTheSystem.orRefused("its mount cannot be told: ")
      }
      defer { close(place) }
      guard try OneGateSteps.mount(of: place) == mount else { return .aMount }
      guard try identity(of: place) == IdentityOfAFolder(its) else { throw another }
      let path = "/proc/self/fd/\(place)"
      // where it may not, what cannot be removed out of it then says so
      if rightsAreGivenBack { unsafe chmod(path, 0o700) }
      let folder = unsafe openUninterrupted(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
      guard folder >= 0 else { throw DeniedByTheSystem.orRefused() }
      return .folder(folder)
    #else
      guard UInt64(bitPattern: Int64(its.st_dev)) == mount else { return .aMount }
      let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
      var folder = unsafe openatUninterrupted(parent, name, flags)
      if folder < 0, errno == EACCES, givesRightsBack {
        try giveRightsBack(name, its, in: parent)
        folder = unsafe openatUninterrupted(parent, name, flags)
      }
      guard folder >= 0 else {
        let code = errno
        if code == ENOENT { return .none }
        let error = DeniedByTheSystem.orRefused()
        if isGuardedByMacOS(name, refusedBy: code) { return .guarded(error) }
        throw error
      }
      do {
        guard try OneGateSteps.mount(of: folder) == mount else {
          close(folder)
          return .aMount
        }
        guard try identity(of: folder) == IdentityOfAFolder(its) else { throw another }
      } catch {
        close(folder)
        throw error
      }
      if rightsAreGivenBack { _ = fchmod(folder, 0o700) }
      return .folder(folder)
    #endif
  }

  #if os(macOS)
    /// Gives this user all rights to the folder that `its` tells of, which it may not read; where that cannot be done, the
    /// next open says why. One that may be searched is opened for that alone, compared, and changed by its descriptor. macOS
    /// opens none that may not be searched either, so that one is compared and then changed by its name: a folder of this
    /// user's that is moved to the name between the two is given these rights in its place, and is not removed, as
    /// `opened` compares what it opens again.
    private func giveRightsBack(_ name: [CChar], _ its: stat, in parent: Int32) throws {
      let searched = unsafe openatUninterrupted(
        parent, name, openedToBeSearchedAlone | O_NOFOLLOW | O_CLOEXEC)
      if searched >= 0 {
        defer { close(searched) }
        guard try identity(of: searched) == IdentityOfAFolder(its) else { return }
        if fchmod(searched, 0o700) == 0 { return }
      }
      var now = stat()
      guard unsafe fstatat(parent, name, &now, AT_SYMLINK_NOFOLLOW) == 0,
        IdentityOfAFolder(now) == IdentityOfAFolder(its)
      else { return }
      _ = unsafe fchmodat(parent, name, 0o700, AT_SYMLINK_NOFOLLOW)
    }
  #endif

  private func identity(of descriptor: Int32) throws -> IdentityOfAFolder {
    var its = stat()
    guard unsafe fstat(descriptor, &its) == 0 else {
      throw Refused("which folder it is cannot be told: \(systemsWords())")
    }
    return IdentityOfAFolder(its)
  }

  /// Whether another file or folder is mounted under that name; false where nothing has that name any more.
  private func isAMount(_ name: [CChar], in parent: Int32) throws -> Bool {
    #if os(Linux)
      let place = unsafe openatUninterrupted(
        parent, name, openedForItsPlaceAlone | O_NOFOLLOW | O_CLOEXEC)
      guard place >= 0 else {
        if errno == ENOENT { return false }
        throw Refused("it cannot be opened: \(systemsWords())")
      }
      defer { close(place) }
      return try OneGateSteps.mount(of: place) != mount
    #else
      var its = stat()
      guard unsafe fstatat(parent, name, &its, AT_SYMLINK_NOFOLLOW) == 0 else {
        if errno == ENOENT { return false }
        throw Refused("the device it is on cannot be told: \(systemsWords())")
      }
      return UInt64(bitPattern: Int64(its.st_dev)) != mount
    #endif
  }
}
