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

  /// `files` is every file of the repository at `root`.
  func refuse(in files: [String], of root: String, fix: String) throws {
    try refuse(in: files, fix: fix) { try textOfATrackedFile("\(root)/\($0)") }
  }

  /// Refuses each such line by its place, and an exception whose files hold none, as one left behind would let the next
  /// such line pass unseen. `files` is every file of the repository, `text` what one holds, nil for one that is gone.
  func refuse(in files: [String], fix: String, text: (String) throws -> String?) throws {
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
      let held: String
      switch try Self.held(by: file, text: text) {
      case .gone: continue
      case .text(let text): held = text
      case .noText(let why):
        // an exception may stand for a file that is no text
        if exceptions.isEmpty { unread.append(why) }
        unused.subtract(exceptions)
        continue
      }
      // of the whole text, as a line alone does not say that it is of a private key's body
      lazy var told = linesWithoutKeys(held)
      for (index, line) in held.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        .enumerated() where try expression.firstMatch(in: line) != nil
      {
        if exceptions.isEmpty, found.count == shown {
          more += 1
        } else if exceptions.isEmpty {
          found.append(
            "\(file):\(index + 1): "
              + cutWithoutKeys(
                told[index].trimmingCharacters(in: .whitespaces), to: .firstCharacters(240)
              ).text)
        }
        unused.subtract(exceptions)
      }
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

  private enum Held {
    case gone
    case text(String)
    case noText(why: String)
  }

  /// A file the system does not give ends the look, as that says nothing of the file.
  private static func held(by file: String, text: (String) throws -> String?) throws -> Held {
    do { return try text(file).map { .text($0) } ?? .gone } catch let error as NotRead {
      throw error
    } catch { return .noText(why: "\(error)") }
  }

  /// Why the rule cannot be judged, `whys` saying of each file it reads that is no text why it is none; nil where none is.
  private func refusal(ofThoseOfNoText whys: [String]) -> String? {
    if whys.isEmpty { return nil }
    return
      "\(whys.joined(separator: "\n"))\nwhether the files above hold what \(pattern) takes cannot be told: name the files it is "
      + "of by their \"\(DescriptionKey.endings.rawValue)\", or these in \"\(DescriptionKey.except.rawValue)\""
  }

  /// What `refuse` says of the files it cannot read as text, with no look at their lines.
  func refusalOfThoseOfNoText(
    in files: [String], text: (String) throws -> String?
  ) throws -> String? {
    var whys: [String] = []
    for file in files.sorted()
    where reads(file) && !except.contains(where: { isInside(file, folder: $0) }) {
      if case .noText(let why) = try Self.held(by: file, text: text) { whys.append(why) }
    }
    return refusal(ofThoseOfNoText: whys)
  }
}

extension Description {
  /// Refuses each `refuse-lines`, of every system, that reads a file which is no text: the description and the files say it,
  /// so its writer learns it with no step run. `files` is every file of the repository at `root`.
  package func refuseRulesOnLinesOfNoText(in files: [String], of root: String) throws {
    // each file is read once, however many rules are on it, and its text is not kept
    var looked: [String: Result<String?, any Error>] = [:]
    var refusals: [String] = []
    for part in parts {
      for entry in part.checks + part.steps {
        guard case .refuseLines(let lines) = entry.kind else { continue }
        let refusal = try lines.refusalOfThoseOfNoText(in: files) { file in
          let known =
            looked[file] ?? Result { try textOfATrackedFile("\(root)/\(file)").map { _ in "" } }
          looked[file] = known
          return try known.get()
        }
        if let refusal {
          refusals.append(
            "\(descriptionFile):\(entry.line): the \"\(DescriptionKey.refuseLines.rawValue)\" of \(part.name)/\(entry.name) reads files "
              + "that are no text:\n\(refusal)")
        }
      }
    }
    if !refusals.isEmpty { throw Refused(refusals.joined(separator: "\n")) }
  }
}

/// What a file git lists holds, nil where it is deleted and the deletion not yet committed. One whose lines cannot be read
/// is refused, as it would pass unseen, a link that leads nowhere or round in a circle among them, and so is one of which the
/// system does not say whether it is there.
func textOfATrackedFile(_ path: String) throws -> String? {
  if try attributesIfThere(at: path) == nil { return nil }
  if isFolder(path) {
    throw Refused("\(path) is a link to a folder, or a repository within this one")
  }
  let text: String?
  do throws(NotRead) { text = try textInUTF8(ofFile: path) } catch {
    let leadsRound = isFollowedWithoutEnd(path)
    // the link stands there still, so nobody took a file away
    guard error.isGone || leadsRound,
      let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: path)
    else { throw error }
    throw Refused(
      "\(path) is a link to \(destination), \(leadsRound ? "which leads round in a circle" : "where nothing stands")"
    )
  }
  guard let text else { throw Refused("\(path) is no text in UTF-8") }
  return text
}

/// Whether the system gives up following the links that `path` leads by, as where they lead round in a circle.
private func isFollowedWithoutEnd(_ path: String) -> Bool {
  var its = stat()
  return unsafe stat(path, &its) != 0 && errno == ELOOP
}
