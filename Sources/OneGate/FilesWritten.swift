import Foundation

/// What a file held when it was read, by a hash of its every byte (that of `Data` itself reads the first 80 alone). It
/// differs from run to run, so it is kept in no file.
struct HashOfBytes: Equatable {
  private let hash: Int

  init(_ bytes: Data) {
    var hasher = Hasher()
    unsafe bytes.withUnsafeBytes { unsafe hasher.combine(bytes: $0) }
    hash = hasher.finalize()
  }
}

/// Makes the file `path`, where none stands, of `bytes`: not by `Data.write(to:)`, which on Linux syncs each file to the
/// disk, a millisecond or more, whatever its options. No other user may open it. Where the disk is full it throws and
/// leaves what it made.
func makeFile(_ path: String, holding bytes: Data) throws {
  func refusal() -> POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
  let descriptor = unsafe openUninterrupted(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
  guard descriptor >= 0 else { throw refusal() }
  do {
    try unsafe bytes.withUnsafeBytes { whole in
      var written = 0
      while written < whole.count {
        let rest = unsafe UnsafeRawBufferPointer(rebasing: whole[written...])
        let count = unsafe write(descriptor, rest.baseAddress, rest.count)
        if count < 0 && errno == EINTR { continue }
        guard count > 0 else { throw refusal() }
        written += count
      }
    }
  } catch {
    close(descriptor)
    throw error
  }
  // a file on a network's volume may be told of a full disk here first; one that a signal interrupts is closed all the
  // same, and is never called again, as the number may be another file's by then
  guard close(descriptor) == 0 || errno == EINTR else { throw refusal() }
}

/// How the name begins of each new file that `writeWhole` makes, before a UUID, until it takes the place of the one it is
/// made for: a run that is killed leaves one so named, which `clearingWhatAKilledRunLeft` knows by it.
let beginningOfANewFile = ".one-gate-new-"

/// Refuses to write over `file` of `repository` where an editor or another agent saved it, or took it away, while `tool`
/// worked on what was read of it: `isWhatWasRead` is given what it holds now. The refusal ends no other file's layout, as
/// `NotRead` would. `rest` ends it with what else is not done.
func refuseOneSavedMeanwhile(
  _ file: String, in repository: String, while tool: String, rest: String = "",
  _ isWhatWasRead: (Data) throws -> Bool
) throws {
  let now: Data
  do { now = try bytes(ofFile: "\(repository)/\(file)") } catch {
    throw Refused(
      error.isGone
        ? "\(file) was taken away while \(tool) ran: run one-gate format again\(rest)"
        : "\(file) was not read again before it is written, as the system answered \(error.why): it is left as it was, so "
          + "mend that and run one-gate format again\(rest)")
  }
  if try !isWhatWasRead(now) {
    throw Refused(
      "\(file) was changed while \(tool) ran, and is left so: run one-gate format again\(rest)")
  }
}

/// Writes `bytes` as what `file` of `repository` holds, whole or not at all and over nothing but what was read of it: a
/// new file of the same mode is made beside it, whole, then `isWhatWasRead` looks at what the file holds now
/// (`refuseOneSavedMeanwhile`), and as the last act the new one takes its place in one go.
///
/// So neither a kill nor a full disk leaves it empty or cut short where no commit holds what it held. It guards against
/// no loss of power: nothing is synced to the disk, as git syncs no file that it writes in a working tree. A save in the
/// microseconds between the look and the rename is still lost, as no system call renames only over a file that holds
/// what it held, and so is what a program writes later into the old file, which it had open. Where the system refuses the
/// rename, as over a file that is a mount of its own, its words are the error, and nothing is written in place.
///
/// The new file is of the user who runs this, whoever owned the old one, and has none of its extended attributes;
/// another hard link to the old one keeps the old text. A symbolic link stays one, and the file it names is replaced, the
/// new one made in that one's folder. `rest` ends a refusal with what else is not done.
func writeWhole(
  _ bytes: Data, as file: String, in repository: String, while tool: String, rest: String = "",
  over isWhatWasRead: (Data) throws -> Bool
) throws {
  // by a link's own name the new file would take the link's place
  let place = URL(fileURLWithPath: "\(repository)/\(file)").resolvingSymlinksInPath().path
  // not on another volume, from which nothing is renamed to this one
  let new = "\(folderHolding(place))/\(beginningOfANewFile)\(UUID().uuidString)"
  let files = FileManager.default
  func cannot(_ why: String) -> Refused {
    Refused(
      "\(file) cannot be written: \(why): mend that (a new file is put in its place, so this user has to be allowed to "
        + "write in its folder) and run one-gate format again\(rest)")
  }
  do {
    do {
      try makeFile(new, holding: bytes)
      try files.setAttributes(
        files.attributesOfItem(atPath: place).filter { $0.key == .posixPermissions },
        ofItemAtPath: new)
    } catch {
      // a file that is gone, its folder with it, is told as that
      try refuseOneSavedMeanwhile(file, in: repository, while: tool, rest: rest, isWhatWasRead)
      throw cannot(systemsWords(of: error))
    }
    try refuseOneSavedMeanwhile(file, in: repository, while: tool, rest: rest, isWhatWasRead)
    if unsafe rename(new, place) != 0 { throw cannot(systemsWords()) }
  } catch {
    // one that was never made is not there to remove, and one that stays is the next run's to clear
    try? files.removeItem(atPath: new)
    throw error
  }
}

/// Whether `path` is of a new file that `writeWhole` makes, and so of no writer's.
func isANewFile(_ path: String) -> Bool {
  let name = (path as NSString).lastPathComponent
  return name.hasPrefix(beginningOfANewFile)
    && UUID(uuidString: String(name.dropFirst(beginningOfANewFile.count))) != nil
}

/// The new files that stand in a folder of `repository` in which git lists a file, those git ignores among them, but none
/// that git holds.
private func newFilesNotHeldByGit(in repository: String) throws -> [String] {
  let held = try answer(git(["ls-files", "-z", "--cached"]), in: repository)
    .split(separator: "\0").map(String.init)
  let others = try answer(
    git(["ls-files", "-z", "--others", "--exclude-standard"]), in: repository
  ).split(separator: "\0").map(String.init)
  let folders = Set((held + others).map(folderHolding)).union([""])
  let found = try folders.flatMap { folder -> [String] in
    // git lists a folder's files until its deletion is committed
    if !isFolder("\(repository)/\(folder)") { return [] }
    do throws(NotRead) {
      return try names(inFolder: "\(repository)/\(folder)")
        .filter(isANewFile).map { folder.isEmpty ? $0 : "\(folder)/\($0)" }
        .filter { !isFolder("\(repository)/\($0)") }
    } catch {
      throw Refused("the folder \(folder) cannot be read: \(error.why): mend that")
    }
  }
  return Set(found).subtracting(held).sorted()
}

private let whoseANewFileIs =
  "which a run of one-gate format that was killed left as it wrote it"

/// `work`'s answer, with `repository` held as one that a run may be writing in. Before it, each new file that a killed run
/// left there is removed and said, but one git holds, which `one-gate test` refuses; where another run holds the
/// repository so, what stands there may be what that one writes, and is left and said. Where the system gives no lock,
/// nothing tells whether one does: none is removed, and that is said. `lock` is as `whileWriting` takes it.
func clearingWhatAKilledRunLeft<Made>(
  in repository: String, lock: (Int32, Int32) -> Int32 = flock, say: (Line) -> Void,
  _ work: () throws -> Made
) throws -> Made {
  try whileWriting(in: repository, lock: lock, say: say) { held in
    if case .notAtAll(let why) = held {
      say(
        .passed(
          "gate: the system gives no lock on the folder \(repository), \(why), so nothing tells whether another one-gate "
            + "format runs in it, and what a killed one left there is not looked for"))
      return
    }
    for file in try newFilesNotHeldByGit(in: repository) {
      if held == .withOthers {
        say(
          .passed(
            "gate: \(file) is left, as another one-gate format runs in this clone and may be writing it"
          ))
        continue
      }
      do { try FileManager.default.removeItem(atPath: "\(repository)/\(file)") } catch {
        throw Refused(
          "\(file), \(whoseANewFileIs), cannot be removed: \(systemsWords(of: error)): mend that and run "
            + "\(typedInAShell(["rm", "--", file]))")
      }
      say(.passed("gate: removed \(file), \(whoseANewFileIs)"))
    }
  } work: {
    try work()
  }
}

/// Refuses the new files that git lists, held by it or not: what a killed run left is no file of a commit.
func refuseNewFilesLeft(repository: String) throws {
  let found = try files(under: ["."], endingIn: "", repository: repository).filter(isANewFile)
  if !found.isEmpty {
    throw Refused(
      "\(found.joined(separator: " ")): \(whoseANewFileIs), or one that runs now writes, beside the file it is for, and "
        + "part of no commit: once none runs, run \(typedInAShell(["rm", "--"] + found))")
  }
}
