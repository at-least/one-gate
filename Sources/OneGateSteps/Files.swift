package import Foundation
import Synchronization

/// The files under `folders` of `repository` whose names end in `suffix`, each as a path in `repository`: those git
/// tracks and those it would add, so what a .gitignore holds (a build's folders, node_modules) is never among them. A
/// folder may be a file itself. A build's output, Gradle's JUnit reports among it, is never listed: it is read where
/// the build wrote it.
package func files(under folders: [String], endingIn suffix: String, repository: String) throws
  -> [String]
{
  for folder in folders where !FileManager.default.fileExists(atPath: "\(repository)/\(folder)") {
    throw Refused("\(folder) is not in \(repository): give the gate the path it moved to")
  }
  // git lists every file where it is given no folder
  if folders.isEmpty { return [] }
  let listed = try answer(
    git(
      ["--literal-pathspecs", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--"]
        + folders),
    in: repository)
  return Set(listed.split(separator: "\0").map(String.init))
    // a file deleted and not yet committed is listed too
    .filter {
      $0.hasSuffix(suffix) && FileManager.default.fileExists(atPath: "\(repository)/\($0)")
    }
    .sorted()
}

/// The folder that holds what `path` names: "" where the path has no folder, "/" for one at the root. On Linux
/// NSString's `deletingLastPathComponent` ends the process, with no word, on a path of one letter ("a", "a/"). It
/// answers as this does but where slashes stand side by side: this leaves those in the folder's name as they are, "a//b"
/// for "a//b/c" where it answers "a/b", and "//" is the root here, where it answers "".
package func folderHolding(_ path: String) -> String {
  let slash = UInt8(ascii: "/")
  func withoutSlashesAtItsEnd(_ part: Substring.UTF8View) -> Substring.UTF8View {
    part.prefix(upTo: part.lastIndex { $0 != slash }.map(part.index(after:)) ?? part.startIndex)
  }
  let named = withoutSlashesAtItsEnd(path[...].utf8)
  guard let last = named.lastIndex(of: slash) else {
    return named.isEmpty && !path.isEmpty ? "/" : ""
  }
  let folder = withoutSlashesAtItsEnd(named.prefix(upTo: last))
  return folder.isEmpty ? "/" : String(Substring(folder))
}

/// The path of what stands at `parts`, each a path in the one before it, as git lists it: with no `.` in it, as which
/// SwiftPM tells of a target whose folder is its package's own. "" where all of them are the root.
package func pathAsGitListsIt(_ parts: String...) -> String {
  parts.flatMap { $0.split(separator: "/") }.filter { $0 != "." }.joined(separator: "/")
}

/// A file whose bytes, or a folder whose names, the system did not give, with the system's own words, which alone tell the
/// cause (its rights, the volume it is on): the machine is to be mended and no file, so it ends the run and is no finding
/// about the file.
package struct NotRead: Error, CustomStringConvertible {
  package let path: String
  package let why: String
  /// Nothing stands at the path, as another took it away.
  package let isGone: Bool
  /// The system's error, nil where the words are of none.
  var code: POSIXErrorCode?

  package var description: String {
    "\(path) was not read, as the system answered \(why): nothing is known of what it holds, so mend what keeps this "
      + "process from it, its rights or the volume it is on, and run the command again"
  }
}

extension NotRead {
  /// By the `error` that the system gave for the path.
  init(path: String, answering error: Int32) {
    self.init(
      path: path, why: systemsWords(of: error), isGone: [ENOENT, ENOTDIR].contains(error),
      code: POSIXErrorCode(rawValue: error))
  }
}

/// To its end, whatever length the system tells of it, which is 0 of a file of /proc. Not by Foundation, which gives an
/// opening that a signal interrupted as an error.
package func bytes(ofFile path: String) throws(NotRead) -> Data {
  var bytes = Data()
  try eachPiece(ofFile: path) { piece in
    bytes += piece
    return true
  }
  return bytes
}

/// The bytes of a file, nil where nothing stands at the path. One that stands there and is not read is an error, as nil
/// would tell its reader that there is none.
package func bytesIfThere(ofFile path: String) throws(NotRead) -> Data? {
  do throws(NotRead) { return try bytes(ofFile: path) } catch {
    if error.isGone { return nil }
    throw error
  }
}

/// As `bytesIfThere`, read as UTF-8.
package func textIfThere(ofFile path: String) throws(NotRead) -> String? {
  try bytesIfThere(ofFile: path).map { String(decoding: $0, as: UTF8.self) }
}

/// What the system says of a file, a folder or a link itself, nil where nothing stands at the path.
package func attributesIfThere(at path: String) throws(NotRead) -> [FileAttributeKey: Any]? {
  do { return try FileManager.default.attributesOfItem(atPath: path) } catch {
    if [.ENOENT, .ENOTDIR].contains(systemsCode(of: error)) { return nil }
    throw NotRead(path: path, why: systemsWords(of: error), isGone: false)
  }
}

/// The names in a folder, in the system's order. One that is not listed to its end is an error, as a short list would tell
/// its reader that the rest is not there, and so is one that is not there or is a file. The system is asked and not
/// Foundation, which on macOS says of a folder that is not there an OSStatus (fnfErr) and no errno, lists none of the names
/// where they may be read and what they name may not be looked at, and whose error is several lines.
package func names(inFolder path: String) throws(NotRead) -> [String] {
  let folder = unsafe openUninterrupted(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
  guard folder >= 0 else { throw NotRead(path: path, answering: errno) }
  var names: [String] = []
  do {
    try eachName(closing: folder) { name in
      names.append(text(ofName: name))
      return true
    }
  } catch { throw NotRead(path: path, why: "\(error)", isGone: false) }
  return names
}

/// As `names(inFolder:)`, nil where no folder stands at the path, a file there too.
package func namesIfThere(inFolder path: String) throws(NotRead) -> [String]? {
  do throws(NotRead) { return try names(inFolder: path) } catch {
    if error.isGone { return nil }
    throw error
  }
}

/// The path of all that stands below a folder, in it, as Foundation lists them, which follows no link: its error, of several
/// lines, is told in the system's words.
package func pathsBelow(folder path: String) throws(NotRead) -> [String] {
  do { return try FileManager.default.subpathsOfDirectory(atPath: path) } catch {
    let isGone = [.ENOENT, .ENOTDIR].contains(systemsCode(of: error))
    throw NotRead(path: path, why: systemsWords(of: error), isGone: isGone)
  }
}

/// Gives `look` the bytes of a file of any length piece by piece, `most` in memory at once, until it answers false: the
/// rest is then not read.
package func eachPiece(
  ofFile path: String, ofAtMost most: Int = bytesReadAtOnce,
  until look: (_ piece: ArraySlice<UInt8>) -> Bool
) throws(NotRead) {
  let descriptor = unsafe openUninterrupted(path, O_RDONLY | O_CLOEXEC)
  guard descriptor >= 0 else { throw NotRead(path: path, answering: errno) }
  defer { close(descriptor) }
  try eachPieceOfAFile(descriptor, at: path, ofAtMost: most, until: look)
}

/// As `eachPiece(ofFile:)`, by a descriptor of the file at `path`, which stays open.
func eachPieceOfAFile(
  _ descriptor: Int32, at path: String, ofAtMost most: Int = bytesReadAtOnce,
  until look: (_ piece: ArraySlice<UInt8>) -> Bool
) throws(NotRead) {
  var block = [UInt8](repeating: 0, count: most)
  while true {
    let count = unsafe read(descriptor, &block, block.count)
    if count < 0 {
      let error = errno
      // one that waits, as of a pipe with a name, ends at a signal that asks this run to end
      if error == EINTR, interruptingSignal == nil || !readMayWaitForAProgram(descriptor) {
        continue
      }
      throw NotRead(path: path, answering: error)
    }
    if count == 0 || !look(block[..<count]) { return }
  }
}

/// The bytes of a text that come piece by piece, cut between characters of UTF-8 alone: one that a piece ends in is
/// given with the next, so that each piece is decoded as it is among all of them at once.
package struct WholeCharacters {
  /// The beginning of a character whose end is to come.
  private var begun: [UInt8] = []

  package init() {}

  package mutating func with(_ piece: some Collection<UInt8>, isTheLast: Bool = false) -> [UInt8] {
    var whole = begun + piece
    begun = []
    // one begins at a byte of 0xC0 or more, and has three more at the most
    if !isTheLast, let start = whole.indices.suffix(3).last(where: { whole[$0] & 0xC0 != 0x80 }),
      whole[start] >= 0xC0
    {
      begun = Array(whole[start...])
      whole.removeLast(begun.count)
    }
    return whole
  }
}

/// The text of a file, nil where its bytes are no UTF-8.
package func textInUTF8(ofFile path: String) throws(NotRead) -> String? {
  String(data: try bytes(ofFile: path), encoding: .utf8)
}

/// As `textInUTF8`, for a file of which nothing can be told where it is no text: one that is none is Foundation's own error, as
/// who wrote the file, and so what mends it, is not known here (`saidOfAnEnd`).
package func textOfAll(ofFile path: String) throws -> String {
  guard let text = try textInUTF8(ofFile: path) else {
    throw CocoaError.error(
      .fileReadInapplicableStringEncoding, userInfo: [NSFilePathErrorKey: path],
      url: URL(fileURLWithPath: path))
  }
  return text
}

/// What `read` makes of the text of each of `files`, paths in `folder`, in their order: nil for one that is no text in
/// UTF-8. The files are read at once, on every core, and of several that are not read the first is told (`atOnce`).
package func fromEachText<Answer: Sendable>(
  _ files: [String], in folder: String,
  _ read: @Sendable (_ file: String, _ text: String) -> Answer
) throws(NotRead) -> [Answer?] {
  try atOnce(files) { file throws(NotRead) in
    try textInUTF8(ofFile: "\(folder)/\(file)").map { read(file, $0) }
  }
}

/// What the threads of one call share: the item the next of them takes, and what they made of those before it.
private struct ItemsTaken<Answer> {
  var next = 0
  var answers: [Int: Answer] = [:]

  /// The place of the item that the thread asking takes, nil once all are taken.
  mutating func takeOne(of count: Int) -> Int? {
    guard next < count else { return nil }
    defer { next += 1 }
    return next
  }
}

/// What `work` makes of each of `items`, in their order, as many at once as the machine has cores, and never more than
/// `most`. It throws the first one's error, in that order, and nothing where `work` throws nothing. The items are alike:
/// one called by the work of another gets the cores divided by the items of that one, so of 20 on 24 cores each works on
/// its own files one after another. The threads are the system's, which gives fewer while others use them, one alone at the
/// least, so no item may wait for another. What takes unlike times, or is to run side by side, is given to `eachOnAThread`.
package func atOnce<Item: Sendable, Answer: Sendable, Failure: Error>(
  _ items: [Item], atMost most: Int = .max, _ work: @Sendable (Item) throws(Failure) -> Answer
) throws(Failure) -> [Answer] {
  let taken = Mutex(ItemsTaken<Result<Answer, Failure>>())
  let carried = CarriedToAThread()
  DispatchQueue.concurrentPerform(iterations: min(most, items.count)) { _ in
    while let index = taken.withLock({ $0.takeOne(of: items.count) }) {
      let answer = carried.given { Result { () throws(Failure) in try work(items[index]) } }
      taken.withLock { $0.answers[index] = answer }
    }
  }
  let all = taken.withLock { $0.answers }
  var made: [Answer] = []
  for index in items.indices {
    guard let answer = all[index] else {
      fatalError("item \(index) of \(items.count) worked on at once gave no answer")
    }
    made.append(try answer.get())
  }
  return made
}

/// What `work` makes of each of `items`, in their order, `most` at once, on as many threads of the call's own, however few
/// the cores: they mostly wait for programs, and `atOnce` in one of them has every core.
package func eachOnAThread<Item: Sendable, Answer: Sendable>(
  _ items: [Item], atMost most: Int, _ work: @escaping @Sendable (Item) -> Answer
) -> [Answer] {
  // the function's own: each thread leaves its answers in it, and all have ended before they are read
  let taken = Mutex(ItemsTaken<Answer>())
  let running = DispatchGroup()
  let carried = CarriedToAThread()
  for _ in 0..<min(most, items.count) {
    running.enter()
    let thread = Thread {
      while let index = taken.withLock({ $0.takeOne(of: items.count) }) {
        let answer = carried.given { work(items[index]) }
        taken.withLock { $0.answers[index] = answer }
      }
      running.leave()
    }
    // the main thread's, as what reads Swift's syntax goes as deep as the code is nested, and macOS gives others 512 KB
    thread.stackSize = 8 << 20
    thread.start()
  }
  running.wait()
  let all = taken.withLock { $0.answers }
  return items.indices.map { index in
    guard let answer = all[index] else {
      fatalError("item \(index) of \(items.count) worked on by a thread gave no answer")
    }
    return answer
  }
}

/// Whether a folder is at the path, a link to one included.
package func isFolder(_ path: String) -> Bool {
  var folder: ObjCBool = false
  return unsafe FileManager.default.fileExists(atPath: path, isDirectory: &folder)
    && folder.boolValue
}

/// Whether the path is a symbolic link itself, whatever it leads to; false where there is nothing.
package func isLink(_ path: String) throws -> Bool {
  do {
    return try FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType
      == .typeSymbolicLink
  } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
    return false
  }
}

/// The lines its first 512 bytes hold, none where nothing stands at the path. One that stands there and is not read is an
/// error, as no lines would tell its reader that it is no script, or that no generator says that it wrote it.
package func firstLines(ofFile file: String) throws(NotRead) -> [Substring] {
  var start = ""
  do throws(NotRead) {
    try eachPiece(ofFile: file, ofAtMost: 512) { piece in
      start = String(decoding: piece, as: UTF8.self)
      return false
    }
  } catch {
    if error.isGone { return [] }
    throw error
  }
  return start.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
}
