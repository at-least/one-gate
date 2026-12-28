import Foundation

/// `pattern` as a `refuse-lines` reads it: `\b` stands between a letter, a digit or a _ and any other character, where
/// Swift's own is a border of a language's words, of which it finds none after the dot of `app.wait`.
func expression(of pattern: String) throws -> Regex<AnyRegexOutput> {
  try Regex(pattern).wordBoundaryKind(.simple)
}

/// What a `refuse-lines` refuses: each line `pattern` takes a part of, in the files of `among` but those of `except`.
package struct DescribedLines: Equatable, Sendable {
  /// The whole repository, in `among`.
  static let everywhere = "."

  let pattern: String
  let among: [String]
  /// How the names of the files read end, all of them where none is given.
  var endings: [String] = []
  var except: [String] = []

  func reads(_ file: String) -> Bool {
    among.contains { $0 == Self.everywhere || isInside(file, folder: $0) }
      && (endings.isEmpty || endings.contains(where: file.hasSuffix))
  }

  /// Refuses each such line by its place, and an exception whose files hold none, as one left behind would let the next
  /// such line pass unseen. `files` is every file of the repository at `root`, each read in pieces of `most` bytes.
  func refuse(
    in files: [String], of root: String, fix: String, ofAtMost most: Int = bytesReadAtOnce
  ) throws {
    let expression = try expression(of: pattern)
    // the first of the lines found, and the number of the others: a repository may hold any number
    let shown = 60
    var found: [String] = []
    var more = 0
    var unused = Set(except)
    var unread: [String] = []
    for file in files.sorted() where reads(file) {
      let exceptions = except.filter { isInside(file, folder: $0) }
      if !exceptions.isEmpty, exceptions.allSatisfy({ !unused.contains($0) }) { continue }
      // of this file, as one whose end is no text is told to be none, and none of its lines
      var (taken, others): ([LineOfAFile.Place], Int) = ([], 0)
      do {
        try eachLine(ofATrackedFile: "\(root)/\(file)", ofAtMost: most) { line in
          guard try expression.firstMatch(in: line.text) != nil else { return }
          if found.count + taken.count < shown { taken.append(line.place) } else { others += 1 }
        }
      } catch let notJudged as Refused {
        // an exception may stand for a file that is no text
        if exceptions.isEmpty { unread.append(notJudged.description) }
        unused.subtract(exceptions)
        continue
      }
      guard exceptions.isEmpty else {
        if !taken.isEmpty || others > 0 { unused.subtract(exceptions) }
        continue
      }
      more += others
      if taken.isEmpty { continue }
      let told = try told(taken.map(\.bytes), ofATrackedFile: "\(root)/\(file)", ofAtMost: most)
      found += zip(taken, told).map { "\(file):\($0.number): \($1)" }
    }
    var refusals: [String] = []
    if !found.isEmpty {
      let others = more > 0 ? "\n(and \(more) lines more)" : ""
      refusals.append(
        "\(found.joined(separator: "\n"))\(others)\neach line above holds what \(pattern) takes: \(fix)"
      )
    }
    if let refusal = refusal(ofThoseOfNoText: unread) { refusals.append(refusal) }
    if !unused.isEmpty {
      refusals.append(
        "\"\(DescriptionKey.except.rawValue)\" names \(unused.sorted().joined(separator: " ")), and no line there holds what "
          + "\(pattern) takes: delete it from \(descriptionFile)")
    }
    if !refusals.isEmpty { throw Refused(refusals.joined(separator: "\n")) }
  }

  /// The lines at `places` as they are printed. The file is read again from its beginning, as a line alone does not say
  /// that it is of a private key's body; where another program wrote it anew since, what stands at those places now is told,
  /// and its keys are masked all the same.
  private func told(
    _ places: [Range<Int>], ofATrackedFile path: String, ofAtMost most: Int
  ) throws -> [String] {
    var lines = LinesWithoutKeys(places) { line in
      cutWithoutKeys(line.trimmingCharacters(in: .whitespaces), to: .firstCharacters(240)).text
    }
    _ = try eachPiece(ofATrackedFile: path, ofAtMost: most) { lines.read($0) }
    return lines.textEnds()
  }

  /// Why the rule cannot be judged, `whys` saying of each file it reads that is no text why it is none; nil where none is.
  private func refusal(ofThoseOfNoText whys: [String]) -> String? {
    if whys.isEmpty { return nil }
    return
      "\(whys.joined(separator: "\n"))\nwhether the files above hold what \(pattern) takes cannot be told: name the files it is "
      + "of by their \"\(DescriptionKey.endings.rawValue)\", or these in \"\(DescriptionKey.except.rawValue)\""
  }

  /// What `refuse` says of the files it cannot read as text, with no look at their lines: `whyNoText` says of a file why it
  /// is none, nil of one that is.
  func refusalOfThoseOfNoText(
    in files: [String], whyNoText: (String) throws -> String?
  ) throws -> String? {
    refusal(
      ofThoseOfNoText: try files.sorted().filter { file in
        reads(file) && !except.contains { isInside(file, folder: $0) }
      }.compactMap(whyNoText))
  }
}

extension Description {
  /// Refuses each `refuse-lines`, of every system, that reads a file which is no text: the description and the files say it,
  /// so its writer learns it with no step run. `files` is every file of the repository at `root`.
  package func refuseRulesOnLinesOfNoText(in files: [String], of root: String) throws {
    // each file is read once, however many rules are on it
    var looked: [String: String?] = [:]
    var refusals: [String] = []
    for part in parts {
      for entry in part.checks + part.steps {
        guard case .refuseLines(let lines) = entry.kind else { continue }
        let refusal = try lines.refusalOfThoseOfNoText(in: files) { file in
          if let known = looked[file] { return known }
          var why: String?
          do { try eachLine(ofATrackedFile: "\(root)/\(file)") { _ in } } catch let notJudged
            as Refused
          {
            why = notJudged.description
          }
          looked[file] = .some(why)
          return why
        }
        if let refusal {
          refusals.append(
            "\(descriptionFile):\(entry.line): the \"\(DescriptionKey.refuseLines.rawValue)\" of \(part.name)/\(entry.name) reads files "
              + "whose lines cannot be judged:\n\(refusal)")
        }
      }
    }
    if !refusals.isEmpty { throw Refused(refusals.joined(separator: "\n")) }
  }
}

/// The most bytes of one line that are held, as a line is judged whole: a file with a longer one is refused as one that is
/// no text is, since nothing would tell what the rest of the line holds.
let mostBytesOfALine = 16 << 20

/// A line of a file, with no end of a line in it.
struct LineOfAFile {
  struct Place {
    /// From 1.
    let number: Int
    /// Where it stands in the file.
    let bytes: Range<Int>
  }
  let place: Place
  let text: String
}

/// The lines of a text in UTF-8 that is given piece by piece, one that lies across pieces given whole: as `isNewline` parts
/// them, so that `\r\n` is one end, and the last with nothing in it where the text ends with one.
private struct LinesInPieces {
  /// The file's, for what is refused of it.
  let path: String
  private var held: [UInt8] = []
  /// How many bytes stand before those held.
  private var before = 0
  private var number = 1

  init(of path: String) { self.path = path }

  mutating func read(
    _ piece: ArraySlice<UInt8>, _ look: (LineOfAFile) throws -> Void
  ) throws {
    // the bytes of an end that may go on in this piece are looked at again
    var at = max(0, held.count - 2)
    var start = 0
    held += piece
    while at < held.count {
      switch endOfALine(at: at) {
      case .none: at += 1
      case .toCome:
        try refuseTooLong(start..<at)
        dropLines(before: start)
        return
      case .bytes(let count):
        try give(start..<at, look)
        at += count
        start = at
      }
    }
    try refuseTooLong(start..<at)
    dropLines(before: start)
  }

  /// Once all of the text is read.
  mutating func textEnds(_ look: (LineOfAFile) throws -> Void) throws {
    // an end whose second half never came
    if held.last == UInt8(ascii: "\r") {
      try give(0..<(held.count - 1), look)
      dropLines(before: held.count)
    }
    try give(0..<held.count, look)
  }

  private enum EndOfALine {
    case none
    case toCome
    case bytes(Int)
  }

  /// Whether an end of a line begins at a byte held: a line feed, a vertical tab, a form feed, a carriage return with the line
  /// feed behind it, U+0085, U+2028 and U+2029.
  private func endOfALine(at: Int) -> EndOfALine {
    let left = held.count - at
    switch held[at] {
    case 0x0A, 0x0B, 0x0C: return .bytes(1)
    case 0x0D: return left < 2 ? .toCome : .bytes(held[at + 1] == 0x0A ? 2 : 1)
    case 0xC2: return left < 2 ? .toCome : held[at + 1] == 0x85 ? .bytes(2) : .none
    case 0xE2:
      if left < 2 { return .toCome }
      if held[at + 1] != 0x80 { return .none }
      if left < 3 { return .toCome }
      return [0xA8, 0xA9].contains(held[at + 2]) ? .bytes(3) : .none
    default: return .none
    }
  }

  private mutating func give(_ line: Range<Int>, _ look: (LineOfAFile) throws -> Void) throws {
    try refuseTooLong(line)
    // a mark of the order of bytes, with which some editors begin a file, is none of its text
    let mark = before + line.lowerBound == 0 && held.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
    let bytes = (line.lowerBound + mark)..<line.upperBound
    guard let text = String(validating: held[bytes], as: UTF8.self) else {
      throw Refused("\(path) is no text in UTF-8")
    }
    try look(
      LineOfAFile(
        place: LineOfAFile.Place(
          number: number, bytes: (before + bytes.lowerBound)..<(before + bytes.upperBound)),
        text: text))
    number += 1
  }

  private func refuseTooLong(_ line: Range<Int>) throws {
    guard line.count > mostBytesOfALine else { return }
    throw Refused(
      "\(path) has more than \(mostBytesOfALine) bytes on line \(number), the most that are read of one, as a line is judged "
        + "whole")
  }

  private mutating func dropLines(before start: Int) {
    held.removeFirst(start)
    before += start
  }
}

/// Gives `look` each line of a file git lists, read in pieces of `most` bytes, none where it is deleted and the deletion not
/// yet committed. One whose lines cannot be judged is refused, as it would pass unseen: one that is no text in UTF-8, with a
/// line longer than `mostBytesOfALine`, or that `eachPiece(ofATrackedFile:)` refuses. Lines may have been given by then.
func eachLine(
  ofATrackedFile path: String, ofAtMost most: Int = bytesReadAtOnce,
  _ look: (LineOfAFile) throws -> Void
) throws {
  var lines = LinesInPieces(of: path)
  var stopped: (any Error)?
  let isThere = try eachPiece(ofATrackedFile: path, ofAtMost: most) { piece in
    do { try lines.read(piece, look) } catch { stopped = error }
    return stopped == nil
  }
  if let stopped { throw stopped }
  if isThere { try lines.textEnds(look) }
}

/// As `eachPiece(ofFile:)`, of a file git lists, and false where it is deleted and the deletion not yet committed. A link that
/// leads nowhere, round in a circle or to a folder is refused, and one of which the system does not say whether it is
/// there is `NotRead`.
private func eachPiece(
  ofATrackedFile path: String, ofAtMost most: Int, until look: (ArraySlice<UInt8>) -> Bool
) throws -> Bool {
  if try attributesIfThere(at: path) == nil { return false }
  if isFolder(path) {
    throw Refused("\(path) is a link to a folder, or a repository within this one")
  }
  do throws(NotRead) { try eachPiece(ofFile: path, ofAtMost: most, until: look) } catch {
    let leadsRound = isFollowedWithoutEnd(path)
    // the link stands there still, so nobody took a file away
    guard error.isGone || leadsRound,
      let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: path)
    else { throw error }
    throw Refused(
      "\(path) is a link to \(destination), \(leadsRound ? "which leads round in a circle" : "where nothing stands")"
    )
  }
  return true
}

/// Whether the system gives up following the links that `path` leads by, as where they lead round in a circle.
private func isFollowedWithoutEnd(_ path: String) -> Bool {
  var its = stat()
  return unsafe stat(path, &its) != 0 && errno == ELOOP
}
