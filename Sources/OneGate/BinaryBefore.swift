import Foundation

/// A file that git told as binary in a patch, with none of its lines, and that is not deleted.
struct BinaryInAPatch {
  /// Its path, by which it is one file whichever kind of patch told it: of one whose head was longer than
  /// `bytesReadAtOnce`, that head as far as it was read.
  let name: String
  /// Whether nothing stood there before, or with any parent, so that git judged by what is there now alone.
  let isNew: Bool
  /// The path as git wrote it, in quotes where it holds a character that git quotes, nil where the head was not read whole.
  fileprivate let written: [UInt8]?
  fileprivate let mode: String
  fileprivate let id: String
}

/// What the lines before the first hunk of a file's part of a patch say of the file. Only what a binary file's need is
/// taken of them.
struct HeadOfAPart {
  private(set) var isDeleted = false
  private var isNew = false
  private var first: [UInt8] = []
  private var firstIsWhole = true
  /// As git tells no mode where a merge has that of each parent: a link that `-diff` is given to is taken for a file then,
  /// and told as binary.
  private var mode = "100644"
  private var id = ""

  init() {}
  init(_ first: [UInt8], isWhole: Bool) { (self.first, firstIsWhole) = (first, isWhole) }

  mutating func read(_ line: [UInt8]) {
    let words = String(decoding: line, as: UTF8.self).split(separator: " ")
    switch words.first {
    case "new":
      // `new file mode <mode>`, and beside `old mode <mode>` a `new mode <mode>`
      if words.count == 4 { isNew = true }
      mode = String(words.last ?? "")
    case "deleted": isDeleted = true
    case "index" where words.count > 1:
      // index <id>..<id>[ <mode>], and of a merge index <id>,<id>..<id>
      id = words[1].components(separatedBy: "..").last ?? ""
      if words.count > 2 { mode = String(words[2]) }
    case "mode" where words.count == 2:
      // mode <mode>,<mode>..<mode>, of a merge
      mode = words[1].components(separatedBy: "..").last ?? ""
    default: break
    }
  }

  var binary: BinaryInAPatch {
    let path = firstIsWhole ? path : nil
    return BinaryInAPatch(
      name: path.map { unquoted(String(decoding: $0, as: UTF8.self)) }
        ?? String(decoding: first, as: UTF8.self),
      isNew: isNew, written: path, mode: mode, id: id)
  }

  /// `diff --cc <path>` of a merge, and `diff --git a/<path> b/<path>`, whose halves are as long as each other, as a renamed
  /// file is told as one deleted and one new: by their length, as a path may hold blanks.
  private var path: [UInt8]? {
    if first.starts(with: "diff --cc ".utf8) { return Array(first.dropFirst("diff --cc ".count)) }
    guard first.starts(with: "diff --git ".utf8) else { return nil }
    let both = first.dropFirst("diff --git ".count)
    let quote = UInt8(ascii: "\"")
    let half = both.prefix((both.count - 1) / 2)
    return half.first == quote ? [quote] + half.dropFirst("\"a/".count) : Array(half.dropFirst(2))
  }
}

/// The files that git told as binary where what stood there before, or with a parent of a merge, may be all that is: git
/// gives no line of a file of which either side is binary, also where a commit makes text of it, as one that puts in
/// plaintext what git-crypt held encrypted. Which of them is text now is for git to say too, so each is put into a commit
/// that has no parent and holds of the files of one commit these alone, whose patch gives each as new.
///
/// The commits are made by one program of git's, however many files there are, of a list that stands in a file and not in
/// memory; the files' own objects are those that are there.
struct FilesToReadAsNew {
  /// The commits that hold such a file, in their order: none where the files are of what is not committed.
  private(set) var commits: [String] = []
  private let folder: String
  private let list: FileHandle
  private var isEmpty = true

  init(listedIn folder: String) throws {
    self.folder = folder
    try Data().write(to: URL(fileURLWithPath: "\(folder)/files"))
    list = try FileHandle(forWritingTo: URL(fileURLWithPath: "\(folder)/files"))
  }

  mutating func add(_ file: BinaryInAPatch, of commit: (id: String, short: String)?) throws {
    guard let path = file.written else {
      throw Refused(
        "the look for keys met a binary file whose path is longer than git writes twice in "
          + "\(bytesReadAtOnce) bytes, so whether it is text now is not known: give the file a shorter path"
      )
    }
    var lines = Data()
    if isEmpty || commit.map({ $0.id != commits.last }) == true {
      if !isEmpty { lines += Self.endOfACommit }
      let message = commit.map { "\($0.id) \($0.short)" } ?? ""
      lines += Data(
        "reset \(Self.ref)\ncommit \(Self.ref)\nmark :1\ncommitter a <a@example.com> 0 +0000\n".utf8
      )
      lines += Data("data \(message.utf8.count)\n\(message)\n".utf8)
      if let commit { commits.append(commit.id) }
      isEmpty = false
    }
    let quotes = path.first == UInt8(ascii: "\"") ? Data() : Data("\"".utf8)
    lines += Data("M \(file.mode) \(file.id) ".utf8) + quotes + path + quotes + Data("\n".utf8)
    try list.write(contentsOf: lines)
  }

  /// The file that lists the ids of the commits made in `repository`, whose messages are `<id> <short id>` of the commit
  /// whose files each holds; nil where there is no file.
  func made(in repository: String, environment: ProgramEnvironment) throws -> String? {
    if isEmpty { return nil }
    try list.write(contentsOf: Self.endOfACommit)
    try list.close()
    let made = "\(folder)/made"
    try write(
      whatIsPrintedBy: git(["fast-import", "--quiet", "--force", "--date-format=raw"]), to: made,
      in: repository, environment: environment, reading: "\(folder)/files")
    return made
  }

  private static let ref = "refs/made/files"
  /// Has git print the id of the commit before it.
  private static let endOfACommit = Data("get-mark :1\n".utf8)
}
