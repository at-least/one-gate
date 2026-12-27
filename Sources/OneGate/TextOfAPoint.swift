import Foundation

/// The most bytes that the text of a point may have which one project raises for another.
let textRaisedBound = 256_000

/// What stands after the words of one side of `Where:` and `Worked around:` where there is no such place.
let nowhere = "nowhere"

/// Each part of the text by which a project raises a point for a library, in the order they are written, by the word that
/// begins it.
enum PartOfARaisedText: String, CaseIterable {
  case version = "Version"
  case place = "Where"
  case did = "Did"
  case came = "Came"
  case wanted = "Wanted"
  case around = "Worked around"

  /// What is to stand after the word.
  var wanted: String {
    switch self {
    case .version: "<the version of the library that is used>"
    case .place: "<file>:<line> of this checkout, several with a comma between"
    case .did: "<what was called or run, and how>"
    case .came: "<what came of it, in its own words>"
    case .wanted: "<what was needed instead>"
    case .around: "<file>:<line> where this checkout works around it, or \(nowhere)"
    }
  }

  static let form = allCases.map { "\($0.rawValue): \($0.wanted)" }.joined(separator: "\n")
}

/// The text by which a project raises a point, read: `whole` with each line ended by LF, and the places it names.
struct RaisedText: Equatable {
  let whole: String
  let places: [PlaceInAFile]
  /// None where the text says nowhere.
  let around: [PlaceInAFile]

  /// Read by its parts in their order, so that a line of a part which begins as an earlier part does is that part's own.
  /// What is wrong of it is given to `wrong`, each with its fix, and nil answered.
  init?(_ text: String, wrong: inout [String]) {
    let before = wrong.count
    let lines = Array(
      withoutBlankLinesAround(
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)))
    var begins: [(part: PartOfARaisedText, line: Int)] = []
    for part in PartOfARaisedText.allCases {
      func isBegun(_ line: String) -> Bool { line.hasPrefix("\(part.rawValue):") }
      let from = begins.last.map { $0.line + 1 } ?? 0
      if let line = lines[from...].firstIndex(where: isBegun) {
        begins.append((part, line))
      } else if lines.contains(where: isBegun) {
        wrong.append(
          "the line \(part.rawValue): stands before one that it is to follow: the order is "
            + PartOfARaisedText.allCases.map(\.rawValue).joined(separator: ", "))
      } else {
        wrong.append(
          "the text has no line that begins with \(part.rawValue): — write \(part.rawValue): \(part.wanted)"
        )
      }
    }
    if let first = begins.first, first.line > 0 {
      wrong.append(
        "the text begins with words of no part, before \(first.part.rawValue): — put them into the part they are of"
      )
    }
    var said: [PartOfARaisedText: String] = [:]
    for (index, begun) in begins.enumerated() {
      let end = index + 1 < begins.count ? begins[index + 1].line : lines.count
      let words = lines[begun.line..<end].joined(separator: "\n").dropFirst(
        begun.part.rawValue.utf8.count + 1)
      said[begun.part] = words.trimmingCharacters(in: .whitespacesAndNewlines)
      if said[begun.part]?.isEmpty == true {
        wrong.append(
          "nothing stands after \(begun.part.rawValue): — write \(begun.part.rawValue): \(begun.part.wanted)"
        )
      }
    }
    func placesSaid(of part: PartOfARaisedText) -> [PlaceInAFile] {
      guard let words = said[part], !words.isEmpty else { return [] }
      let named = words.split(whereSeparator: { $0 == "," || $0.isNewline })
        .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
      if named.isEmpty {
        wrong.append(
          "no place stands after \(part.rawValue): — write \(part.rawValue): \(part.wanted)")
      }
      return named.compactMap { word in
        guard let place = PlaceInAFile(word) else {
          wrong.append(
            "\(part.rawValue): \(word) is no <file>:<line>: write \(part.rawValue): \(part.wanted)")
          return nil
        }
        return place
      }
    }
    places = placesSaid(of: .place)
    around = said[.around] == nowhere ? [] : placesSaid(of: .around)
    whole = lines.joined(separator: "\n")
    guard wrong.count == before else { return nil }
  }
}

/// A line of a file of a repository, written `<path from the root>:<line>`.
struct PlaceInAFile: Equatable, CustomStringConvertible {
  let file: String
  let line: Int

  var description: String { "\(file):\(line)" }

  init?(_ word: String) {
    guard let colon = word.lastIndex(of: ":"), colon > word.startIndex,
      let line = Int(word[word.index(after: colon)...]), line >= 1
    else { return nil }
    file = String(word[..<colon])
    self.line = line
  }

  /// Why the place is none that others can look up in the commit that is checked out in `root`, with the fix: nil where it is one.
  func whyNotCommitted(in root: String) throws -> String? {
    let object = "HEAD:\(file)"
    guard try answerWhereItPasses(git(["cat-file", "-t", object]), in: root) == "blob" else {
      return
        "\(self): HEAD holds no file \(file): give its path from the root of the checkout, as git ls-files prints it there, and commit "
        + "it first where it is new"
    }
    let (end, _, errors) = try attempt(
      git([
        "--literal-pathspecs", "diff", "--quiet", "--no-ext-diff", "--no-textconv", "HEAD", "--",
        file,
      ]), in: root)
    switch end {
    case .exited(0): break
    case .exited(1):
      return
        "\(self): \(file) is changed and not committed, so nobody else finds the line: commit the change, or put the file back"
    default:
      throw Refused("git diff of \(file) in \(root) ended with \(end.whatHappened): \(why(errors))")
    }
    // in pieces, as nothing bounds a line of a file
    let lines = try reading(whatIsPrintedBy: git(["cat-file", "blob", object]), in: root) { bytes in
      var lines = 0
      while lines < line, let piece = try bytes.piece(endedBy: UInt8(ascii: "\n")) {
        if piece.isTheLast { lines += 1 }
      }
      return lines
    }
    return lines == line
      ? nil : "\(self): \(file) has \(lines) line\(lines == 1 ? "" : "s") at HEAD: give one of them"
  }
}

/// All that `input` gives, as text; refused past `textRaisedBound`, and where it is no UTF-8.
func textRaised(on input: FileHandle) throws -> String {
  var bytes = Data()
  while bytes.count <= textRaisedBound,
    let piece = try input.read(upToCount: textRaisedBound + 1 - bytes.count), !piece.isEmpty
  { bytes += piece }
  guard bytes.count <= textRaisedBound else {
    throw Refused(
      "nothing raised: the text is longer than \(textRaisedBound) bytes: leave out what the library does not need to see "
        + "the fault, as of a log all but the lines that tell it")
  }
  guard let text = String(data: bytes, encoding: .utf8) else {
    throw Refused("nothing raised: the text is no UTF-8: write it anew in UTF-8")
  }
  return text
}
