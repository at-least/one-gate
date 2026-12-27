import Foundation

/// Why the move leaves a line, a file or a name as it is, in the order it says so.
private enum WhyLeft: CaseIterable {
  case shared, namesBoth, fileNames, inALongerName, frozen, secret, binary, link, repository,
    keptName, ownName

  var said: String {
    let whole = "left whole, though it holds \(formerProgram): "
    return switch self {
    case .shared:
      "left, as what both programs share on a machine keeps its name until every repository has moved; what else such a line "
        + "says of \(formerProgram) is yours to write"
    case .namesBoth: "left, as it names both programs already"
    case .fileNames:
      "left, as by the name there git ignores or encrypts a file or finds a submodule, or the gate holds a file as frozen, "
        + "and that file keeps its name, while the other texts that name it were written: put the old name back in those, or "
        + "rename the file in every checkout and change this line"
    case .inALongerName:
      "left, as \(formerProgram) is part of a longer name there, by the letter, the digit or the underscore beside it, or "
        + "stands behind an escape as \\n, or in capitals, as in a variable's name, where one-gate has ONE_GATE: write it "
        + "yourself where it is the program"
    case .frozen: "\(whole)\(OneGate.said(.frozen)) names it, so no mend may change it"
    case .secret: "\(whole)a secret of git-crypt's, so no line of it is shown"
    case .binary: "\(whole)a binary file, by its bytes or by .gitattributes"
    case .link: "\(whole)a symbolic link to what is named so: make it anew where that was renamed"
    case .repository: "\(whole)a repository of its own, which moves by itself"
    case .keptName:
      "the name stays, as a secret of git-crypt's is encrypted by it, \(OneGate.said(.frozen)) holds a file by it, or a "
        + "plan's review is of it: put it back in each text that says one-gate for it now"
    case .ownName:
      "the name is left, as what names it cannot be known: git mv it, or mend each text that says one-gate for it now"
    }
  }
}

/// `one-gate format` in a checkout that the former program runs (`hasNotMoved`), before it lays anything out: writes
/// `one-gate` for that one's name, and OneGate's address of now for the one it had, in every text of the repository, those
/// that no rule of the standard reads (`filesWrittenByHand`) among them, and says each file it wrote and what it left.
///
/// The two files that are named for the former program are renamed last, its description after all else: that one says
/// that the repository has not moved, so what a run that was stopped left is found and written by the next.
///
/// Answers whether it left anything that it lists.
func moveFromTheFormerProgram(repository root: String, say: (Line) -> Void) throws -> Bool {
  say(
    .passed(
      "gate: \(root) has \(formerDescriptionFile) and no \(descriptionFile), so it moves from \(formerProgram) to one-gate"
    ))
  let uncommitted = try pathsNotCommitted(in: root)
  if !uncommitted.isEmpty {
    say(
      .passed(
        "gate: git shows these as changed or untracked already, by other work or by a move that was stopped; they are "
          + "written like the others, and one commit of it all would take them in, so keep out of it what is no part of "
          + "the move:"))
    for path in uncommitted { say(.passed(path)) }
  }
  let paths = try Repository(holding: root).files().filter { !isANewFile($0) }.sorted()
  let frozen = try frozenByTheFormerDescription(in: root)
  let secrets = try secretsOfGitCrypt(among: paths, repository: root)
  // a macro of git's own, which a repository gives its pictures; what has a NUL is found by its bytes
  let binaries = try filesOf("binary", among: paths, repository: root) { $0 == "set" }
  let names = try NamesOfTheFormerProgram()
  var left: [WhyLeft: [String]] = [:]
  var speakingOfBoth: [String] = []
  for path in paths {
    try refuseIfInterrupted()
    let file = "\(root)/\(path)"
    if let target = try? FileManager.default.destinationOfSymbolicLink(atPath: file) {
      if names.stand(in: target) { left[.link, default: []].append("\(path) -> \(target)") }
      continue
    }
    if isFolder(file) {
      if try names.stand(inARepositoryAt: file) { left[.repository, default: []].append(path) }
      continue
    }
    let bytes = try bytes(ofFile: file)
    guard names.mayStand(in: bytes) else { continue }
    let why: WhyLeft? =
      if frozen[path] != nil {
        .frozen
      } else if secrets.contains(path) {
        .secret
      } else if binaries.contains(path) || isBinary(bytes) {
        .binary
      } else {
        nil
      }
    if let why {
      if names.stand(in: textOfAnyBytes(bytes)) { left[why, default: []].append(path) }
      continue
    }
    let moved = names.replaced(in: bytes) { number, line in
      path == formerDescriptionFile
        ? frozen.contains { $0.value == number && names.stand(in: $0.key) }
        : givesNamesOfFiles(line, of: path)
    }
    // by its name once it is renamed, as it is read then
    let place = renamed.first { $0.former == path }?.name ?? path
    for (line, text, why) in moved.left {
      left[why, default: []].append("\(place):\(line): \(text)")
    }
    if moved.written == 0 { continue }
    if names.standBesideThePresent(in: textOfAnyBytes(bytes)) { speakingOfBoth.append(place) }
    try writeWhole(
      moved.bytes, as: path, in: root, while: "one-gate format",
      rest:
        ", which writes it and the files after it: \(formerDescriptionFile) is renamed once all are written"
    ) { $0 == bytes }
    say(
      .passed(
        "gate: \(path): one-gate written in \(moved.written) line\(moved.written == 1 ? "" : "s")"))
  }
  for (former, name) in renamed
  where FileManager.default.fileExists(atPath: "\(root)/\(former)") {
    try refuseIfInterrupted()
    do { _ = try answer(git(["mv", former, name]), in: root) } catch {
      try refuseIfInterrupted()
      throw Refused(
        "\(former) is not renamed \(name): \(error): where git does not hold \(former), add it (git add \(former)), and "
          + "where \(name) stands already, keep one of the two under the name \(former); then run one-gate format again, "
          + "which does what is left")
    }
    say(.passed("gate: \(former) renamed \(name)"))
  }
  let kept = paths.filter {
    secrets.contains($0) || frozen[$0] != nil || $0.hasPrefix(plansFolder)
  }
  for name in namesHoldingTheFormer(in: paths) {
    // a folder's name is part of each path in it
    let isKept = kept.contains { $0 == name || $0.hasPrefix("\(name)/") }
    left[isKept ? .keptName : .ownName, default: []].append(name)
  }
  for why in WhyLeft.allCases {
    guard let places = left[why], !places.isEmpty else { continue }
    say(.passed("gate: \(why.said):"))
    for place in places { say(.passed(place)) }
  }
  if !speakingOfBoth.isEmpty {
    say(
      .passed(
        "gate: one-gate stood in it already, so a line of it that named \(formerProgram) alone was written too, and may have "
          + "been about the program before: read its diff whole:"))
    for place in speakingOfBoth { say(.passed(place)) }
  }
  return !left.isEmpty
}

/// The files that git shows as changed since the last commit, staged or not, and those it does not hold.
private func pathsNotCommitted(in root: String) throws -> [String] {
  try [
    ["diff", try headOrNoFile(of: root), "--name-only", "-z", "--no-renames"],
    ["ls-files", "-z", "--others", "--exclude-standard"],
  ].flatMap { try answer(git($0), in: root).split(separator: "\0").map(String.init) }.sorted()
}

/// The files named for the former program, in the order they are renamed.
private let renamed = [
  (former: formerContainerFile, name: containerFile),
  (former: formerDescriptionFile, name: descriptionFile),
]

/// What is said last once the repository has moved, whether it is laid out or not: the next `one-gate format` is one of a
/// repository that has moved, and says nothing of it. The commit's command is named, as `git mv` staged the renames alone
/// and a plain `git commit` would leave out each line that was written. `arePinsStale` says that a `Package.resolved` is
/// told above with its command (`PinsBeforeALayout`).
func whatIsNextAfterTheMove(isFormatPassed: Bool, leftAnything: Bool, arePinsStale: Bool) -> Line {
  let left = "what is left above where it is to say one-gate"
  let last = "one-gate test, then git add -A and one commit of it all"
  let ofThePins = "the command above of each Package.resolved"
  if isFormatPassed {
    let mends =
      (leftAnything ? ["mend \(left)"] : []) + (arePinsStale ? ["run \(ofThePins)"] : [])
    return .passed(
      "gate: the repository has moved to one-gate"
        + (mends.isEmpty
          ? ", and nothing was left: run \(last)"
          : ": \(mends.joined(separator: ", ")), then run \(last)"))
  }
  return .failed(
    "gate: the repository has moved to one-gate, and one-gate format refused something: mend what is said above"
      + (leftAnything ? ", and \(left)" : arePinsStale ? "" : " (nothing was left)")
      // the layout that is still to come may write the manifest once more
      + ", run one-gate format again, then " + (arePinsStale ? "\(ofThePins), then " : "") + last)
}

/// Whether a line of a file git reads says by their names which files it ignores, how it holds them (as a secret of
/// git-crypt's) or where a submodule is. One written anew would no longer say it of the file, which keeps its name: an
/// ignored file or a secret would then be committed as it is.
private func givesNamesOfFiles(_ line: String, of path: String) -> Bool {
  let line = line.drop(while: \.isWhitespace)
  if line.hasPrefix("#") { return false }
  return switch path.split(separator: "/").last {
  case ".gitignore", ".gitattributes": true
  case ".gitmodules": !line.hasPrefix("url")
  default: false
  }
}

/// The files that the former description names as frozen, each with the line that does. No other key of it is read: once it is renamed, one that
/// one-gate does not take is refused by its line.
func frozenByTheFormerDescription(in root: String) throws -> [String: Int] {
  let text = try bytes(ofFile: "\(root)/\(formerDescriptionFile)")
  let whole: JSONWithLines
  do throws(JSONRefused) {
    whole = try descriptionWithLines(text)
  } catch {
    throw Refused("\(formerDescriptionFile):\(error.line): \(error.why)")
  }
  guard case .object(let members) = whole.value,
    case .object(let frozen)? = members.first(where: {
      $0.key == DescriptionKey.frozen.rawValue
    })?.value.value
  else { return [:] }
  // the reader refuses a key given twice
  return Dictionary(uniqueKeysWithValues: frozen.map { ($0.key, $0.line) })
}

/// The files and folders whose own name holds the former program's, each once, but for the two that are renamed.
private func namesHoldingTheFormer(in paths: [String]) -> [String] {
  let named = paths.filter { path in !renamed.contains { $0.former == path } }.flatMap { path in
    let names = path.split(separator: "/")
    return names.indices.filter { names[$0].contains(formerProgram) }
      .map { names[...$0].joined(separator: "/") }
  }
  return Set(named).sorted()
}

/// By a NUL anywhere, where git looks for one near the start alone, as a font or an archive may have its first further on;
/// or, in what is no UTF-8, by a control byte that no text holds.
private func isBinary(_ bytes: Data) -> Bool {
  if bytes.contains(0) { return true }
  if String(validating: bytes, as: UTF8.self) != nil { return false }
  let ofTexts = "\t\n\u{0C}\r".utf8
  return bytes.contains { ($0 < 0x20 && !ofTexts.contains($0)) || $0 == 0x7F }
}

/// Bytes that are no UTF-8 read a character each, so that what is written of the text is those bytes again; and a byte
/// order mark is a character of it, which `String(data:encoding:)` would leave out.
private func textOfAnyBytes(_ bytes: Data) -> String {
  String(validating: bytes, as: UTF8.self) ?? String(bytes.map { Character(Unicode.Scalar($0)) })
}

/// Looks for the former program's name and for OneGate's former address, each as a word: with no letter, digit or
/// underscore beside it.
private struct NamesOfTheFormerProgram {
  private let names: [(regex: NSRegularExpression, former: String, name: String)]
  private let present: NSRegularExpression
  /// The first name after an `an`, with nothing but spaces and marks between: `one-gate` takes an `a`.
  private let afterAnArticle: NSRegularExpression
  private let inCapitals = formerProgram.uppercased()

  init() throws {
    func word(_ name: String, after before: String = "") throws -> NSRegularExpression {
      let beside = #"[\p{L}\p{Nd}_]"#
      return try NSRegularExpression(
        pattern:
          "(?<!\(beside))\(before)\(NSRegularExpression.escapedPattern(for: name))(?!\(beside))")
    }
    names = try [(formerProgram, "one-gate"), (formerAddressOnGitHub, addressOnGitHub)].map {
      (try word($0), $0, $1)
    }
    present = try word("one-gate")
    afterAnArticle = try word(formerProgram, after: #"([Aa])n([ `"'(*]+)"#)
  }

  /// Whether a line of them is to be looked at.
  func mayStand(in bytes: Data) -> Bool {
    (names.map(\.former) + [inCapitals]).contains { bytes.firstRange(of: Data($0.utf8)) != nil }
  }

  func stand(in text: String) -> Bool { names.contains { stands($0.regex, in: text) } }

  func standBesideThePresent(in text: String) -> Bool {
    stand(in: text) && stands(present, in: text)
  }

  /// Whether a file of the repository in `folder` holds one: none where a submodule is not checked out, as its folder is
  /// then empty.
  func stand(inARepositoryAt folder: String) throws -> Bool {
    guard FileManager.default.fileExists(atPath: "\(folder)/.git") else { return false }
    return try Repository(holding: folder).files().contains { path in
      let file = "\(folder)/\(path)"
      let isALink = (try? FileManager.default.destinationOfSymbolicLink(atPath: file)) != nil
      if isALink || isFolder(file) { return false }
      let bytes = try bytes(ofFile: file)
      return mayStand(in: bytes) && stand(in: textOfAnyBytes(bytes))
    }
  }

  /// The bytes of a text with each line written that is to be, how many those are, and the lines that are left with a
  /// name in them, each that `givesNamesOfFiles` says so of among them. A line ends at its line feed, so what stands before that, a carriage return too, stays.
  func replaced(
    in bytes: Data, givesNamesOfFiles: (_ number: Int, _ line: String) -> Bool
  ) -> (bytes: Data, written: Int, left: [(line: Int, text: String, why: WhyLeft)]) {
    var written = 0
    var left: [(line: Int, text: String, why: WhyLeft)] = []
    var lines = bytes.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
    for index in lines.indices where mayStand(in: lines[index]) {
      let isUTF8 = String(validating: lines[index], as: UTF8.self) != nil
      let text = textOfAnyBytes(lines[index])
      let (line, why) =
        stand(in: text) && givesNamesOfFiles(index + 1, text) ? (text, .fileNames) : moved(text)
      if let why {
        left.append((index + 1, line.trimmingCharacters(in: .whitespacesAndNewlines), why))
      }
      if line == text { continue }
      written += 1
      lines[index] =
        isUTF8 ? Data(line.utf8) : Data(line.unicodeScalars.map { UInt8($0.value) })
    }
    return (Data(lines.joined(separator: [UInt8(ascii: "\n")])), written, left)
  }

  /// The line as the move writes it, and why a name in it stays, where one does.
  private func moved(_ line: String) -> (line: String, left: WhyLeft?) {
    if stand(in: line) {
      if wordsOfWhatIsShared.contains(where: line.contains) { return (line, .shared) }
      if stands(names[0].regex, in: line), stands(present, in: line) { return (line, .namesBoth) }
    }
    let replacements =
      [(afterAnArticle, "$1$2one-gate")] + names.map { ($0.regex, $0.name) }
    let written = replacements.reduce(line) { text, each in
      each.0.stringByReplacingMatches(
        in: text, range: NSRange(text.startIndex..., in: text), withTemplate: each.1)
    }
    let isLeft = [formerProgram, inCapitals].contains(where: written.contains)
    return (written, isLeft ? .inALongerName : nil)
  }

  private func stands(_ regex: NSRegularExpression, in text: String) -> Bool {
    regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
  }
}
