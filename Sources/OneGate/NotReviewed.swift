import Foundation

/// The entries of `"not-reviewed"` as `commit` of `clone` gives them, never as a work tree does. One that its `one-gate.json`
/// writes wrong, which the standard refuses, counts for nothing, so its path is reviewed: each is said, as is a file that is
/// no JSON.
func pathsNotReviewed(at commit: String, in clone: String) throws -> (
  entries: [PathNotReviewed], said: [String]
) {
  let place = "\(descriptionFile) of \(commit.prefix(12))"
  // it fails where the clone lacks the tree, of which a git rev-parse says as of a file that is not there
  let listed = try answer(
    git(["ls-tree", "--format=%(objecttype)", commit, "--", descriptionFile]), in: clone)
  guard !listed.isEmpty else { return ([], []) }
  guard listed == "blob" else {
    return ([], ["\(place) is a \(listed) and no file, so every path is taken for reviewed"])
  }
  let text = try answer(git(["cat-file", "blob", "\(commit):\(descriptionFile)"]), in: clone)
  return entriesNotReviewed(in: Data(text.utf8), at: place)
}

/// The same of the text of a `one-gate.json`, which stands at `place`.
private func entriesNotReviewed(in text: Data, at place: String) -> (
  entries: [PathNotReviewed], said: [String]
) {
  let whole: JSONWithLines
  do { whole = try jsonWithLines(text) } catch {
    return (
      [], ["\(place) is no JSON, at line \(error.line), so every path is taken for reviewed"]
    )
  }
  func member(_ key: DescriptionKey, of object: JSONWithLines) -> JSONWithLines? {
    guard case .object(let members) = object.value else { return nil }
    return members.first { $0.key == key.rawValue }?.value
  }
  guard let list = member(.notReviewed, of: whole) else { return ([], []) }
  func wrong(_ line: Int) -> String {
    "line \(line) of \(place) is no entry of \(said(.notReviewed)), as \(DescriptionKey.notReviewed.example), so what it "
      + "names is taken for reviewed"
  }
  guard case .array(let values) = list.value else { return ([], [wrong(list.line)]) }
  var entries: [PathNotReviewed] = []
  var unread: [String] = []
  for value in values {
    guard case .string(let path)? = member(.path, of: value)?.value,
      case .string(let why)? = member(.why, of: value)?.value,
      PathNotReviewed.fitsALine(path), !why.allSatisfy(\.isWhitespace)
    else {
      unread.append(wrong(value.line))
      continue
    }
    entries.append(PathNotReviewed(path: path, why: onOneLineWithoutKeys(why)))
  }
  return (entries, unread)
}

/// The entries at each of `commits`, by two starts of git however many they are, with one text of the file in memory at a time. A
/// commit whose tree the clone lacks is refused (`pathsNotReviewed`). A file that the tree names and the clone lacks is told as one
/// that is not there, so whoever goes on by a commit with no entries asks for those by themselves.
func entriesNotReviewed(atEachOf commits: [String], in clone: String) throws -> [String:
  [PathNotReviewed]]
{
  try inFolder { scratch in
    let given = "\(scratch)/names"
    /// The file's object at each commit, where there is one.
    var files: [String: String] = [:]
    var withoutATree: [String] = []
    try write(eachLineOf: commits, to: given) { "\($0)^{tree}\n\($0):\(descriptionFile)" }
    try reading(
      whatIsPrintedBy: git(["cat-file", "--batch-check=%(objecttype) %(objectname)"]), in: clone,
      reading: given
    ) { answers in
      func next() throws -> String {
        String(decoding: try answers.part(endedBy: UInt8(ascii: "\n")) ?? [], as: UTF8.self)
      }
      for commit in commits {
        if try !next().hasPrefix("tree ") { withoutATree.append(commit) }
        let file = try next()
        if file.hasPrefix("blob ") { files[commit] = String(file.dropFirst("blob ".count)) }
      }
    }
    for commit in withoutATree { _ = try pathsNotReviewed(at: commit, in: clone) }
    let objects = Set(files.values).sorted()
    var entries: [String: [PathNotReviewed]] = [:]
    try write(eachLineOf: objects, to: given) { $0 }
    try reading(
      whatIsPrintedBy: git(["cat-file", "--batch", "--buffer"]), in: clone, reading: given
    ) { answers in
      for object in objects {
        // id, type and size, then the file and the end of its line
        let line = String(
          decoding: try answers.part(endedBy: UInt8(ascii: "\n")) ?? [], as: UTF8.self)
        guard let size = line.split(separator: " ").last.flatMap({ Int($0) }) else {
          throw Refused("git cat-file gave no size of \(object) in \(clone), but \(line)")
        }
        let text = Data(try answers.take(size, keeping: size))
        _ = try answers.take(1, keeping: 0)
        entries[object] = entriesNotReviewed(in: text, at: object).entries
      }
    }
    return Dictionary(
      uniqueKeysWithValues: commits.map { ($0, files[$0].flatMap { entries[$0] } ?? []) })
  }
}

/// What a range has to do with the entries of `"not-reviewed"`.
struct RangeNotReviewed {
  /// The entries that count for it: those that stand at each commit it begins after and at its end. So no commit frees
  /// itself by the entry it brings, which counts from the next range on, and the range in which an entry goes is read whole.
  let counting: [PathNotReviewed]
  /// The paths whose entries count from the next range on.
  let came: [String]
  /// Those whose entries stood where it began, at one of its commits at least, and are gone at its end.
  let went: [String]
  /// The paths of those that count that a commit of it changes, and how many do.
  let passedOver: [(path: String, commits: Int)]
  /// Whether its commits change nothing else, and its end differs from each commit that it begins after in nothing else, so
  /// that a reviewer has nothing of it to read. The first alone does not say so: git gives a merge's files without those that it took
  /// from one parent as they were, by which it may take back what the other one had changed.
  let isNoneToReview: Bool
  /// What was taken for reviewed as its entry could not be read.
  let said: [String]

  /// Of a range that failed before it was looked at: nothing is passed over.
  static let notLookedAt = RangeNotReviewed()

  private init() {
    (counting, came, went, passedOver, isNoneToReview, said) = ([], [], [], [], false, [])
  }

  init(_ range: ReviewRange, of clone: String) throws {
    let end = try pathsNotReviewed(at: range.tip, in: clone)
    let begins = try range.excluded.map { try pathsNotReviewed(at: $0, in: clone) }
    said = end.said + begins.flatMap(\.said)
    let before = begins.map { Set($0.entries.map(\.path)) }
    let after = Set(end.entries.map(\.path))
    counting = end.entries.filter { entry in before.allSatisfy { $0.contains(entry.path) } }
    let counted = Set(counting.map(\.path))
    came = end.entries.map(\.path).filter { !counted.contains($0) }
    went = Set(before.joined()).subtracting(after).sorted()
    let commits = counting.isEmpty ? [] : try filesOfEachCommit(of: range, in: clone)
    let entries = counting
    passedOver = entries.compactMap { entry in
      let count = commits.count { $0.contains(where: entry.holds) }
      return count > 0 ? (entry.path, count) : nil
    }
    func areHeld(_ files: [String]) -> Bool {
      files.allSatisfy { file in entries.contains { $0.holds(file) } }
    }
    isNoneToReview =
      try !passedOver.isEmpty && commits.allSatisfy(areHeld)
      && range.excluded.allSatisfy { areHeld(try filesThatDiffer($0, range.tip, in: clone)) }
  }

  /// The lines that stand beside the range's own in its note, `reviewed` being the range's words. An older OneGate reads
  /// none of them: `RangeLine` takes them for no range's.
  func lines(of reviewer: Reviewer, reviewed: String) -> [String] {
    let own = "\(reviewer.name) \(reviewer.model)"
    return passedOver.map { "\(own) not-reviewed \(reviewed) \($0.commits) \($0.path)" }
      + came.map { "\(own) not-reviewed-came \(reviewed) \($0)" }
      + went.map { "\(own) not-reviewed-went \(reviewed) \($0)" }
  }
}

/// `entries` as a reader is told them: each path and why.
func named(_ entries: [PathNotReviewed]) -> String {
  entries.map { "\($0.path) (\($0.why))" }.joined(separator: ", ")
}

/// A line that stands beside a finished range's in its note (`RangeNotReviewed.lines`), read back.
struct NotReviewedLine: Equatable {
  enum Kind: Equatable {
    /// Commits of the range changed the path, which no reviewer was asked about.
    case passedOver
    case came
    case went
  }
  let kind: Kind
  /// The commits the range begins after, and its last.
  let excluded: [String]
  let tip: String
  let path: String

  /// nil where `line` is none.
  init?(_ line: String) {
    // the path is the rest of the line, as it may hold blanks
    let words = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: false)
    guard words.count == 5, let dots = words[3].range(of: "..") else {
      return nil
    }
    excluded = words[3][..<dots.lowerBound].split(separator: ",").map(String.init)
    tip = String(words[3][dots.upperBound...])
    guard !excluded.isEmpty, (excluded + [tip]).allSatisfy(isAHash) else { return nil }
    switch words[2] {
    case "not-reviewed-came": (kind, path) = (.came, String(words[4]))
    case "not-reviewed-went": (kind, path) = (.went, String(words[4]))
    case "not-reviewed":
      let rest = words[4].split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
      guard rest.count == 2, Int(rest[0]) != nil else { return nil }
      (kind, path) = (.passedOver, String(rest[1]))
    default: return nil
    }
  }
}

/// The files in which the trees of two commits differ, by their paths.
func filesThatDiffer(_ one: String, _ other: String, in clone: String) throws -> [String] {
  try answer(
    git(["diff-tree", "-r", "--name-only", "-z", "--no-renames", one, other]), in: clone
  ).split(separator: "\0").map(String.init)
}

/// The files that each commit of `range` changes, by their paths; of a merge those that it took from none of its parents
/// as they were, as what it joins are commits of the range too, or were reviewed.
func filesOfEachCommit(of range: ReviewRange, in clone: String) throws -> [[String]] {
  let printed = try answer(
    git(
      [
        // no path in git begins with a /
        "log", "--root", "--format=/%H", "--name-only", "-z", "--no-renames",
        "--diff-merges=combined", range.tip,
      ] + range.excluded.map { "^\($0)" }), in: clone)
  var commits: [[String]] = []
  var isTheFirst = false
  for word in printed.split(separator: "\0") {
    if word.hasPrefix("/") {
      commits.append([])
      isTheFirst = true
      continue
    }
    // a line's end stands before the first file, and the name may begin with another
    let file = isTheFirst && word.first == "\n" ? word.dropFirst() : word
    isTheFirst = false
    guard !commits.isEmpty else { break }
    commits[commits.count - 1].append(String(file))
  }
  guard commits.count == range.commits.count else {
    throw Refused(
      "git log gave the files of \(commits.count) commits of the range up to \(range.tip.prefix(12)) in \(clone), which "
        + "has \(range.commits.count)")
  }
  return commits
}
