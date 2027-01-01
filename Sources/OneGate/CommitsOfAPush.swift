import Foundation

/// What a commit of several holds that a push must not publish, by the word its line says it with: each has a mend of its
/// own.
enum KindOfFind: String, CaseIterable {
  case key
  /// A key in a commit that origin holds already, which no rewording of the commit takes back.
  case pushedKey = "pushed-key"
  /// A file that git-crypt is to encrypt.
  case plaintext

  fileprivate var mend: String {
    switch self {
    case .key: mendOfAKey(commitMended)
    case .pushedKey: mendOfAKey(nil)
    case .plaintext: mendOfPlaintext
    }
  }
}

/// How long a line of standard input may be: a commit is named by some tens of characters.
private let longestNameOfACommit = 4096

/// `one-gate private-names --commit` with several commits, or with those on its standard input: each read as one alone is,
/// all of them to the end, whatever is found, by one pass of git's (`LookAtWhatIsPublished`).
///
/// Each commit that is refused has one line, on standard output: `<short id> <kinds>: <place>: <what>; <place>: <what>…`,
/// the kinds those of `KindOfFind` with a comma between them; past `mostPlacesKept` of its keys or its files the line ends
/// with how many more places there are of each. Those that hold nothing share one more, there too, which says once what was
/// looked for and what was left out. Below them, on standard error, stands the mend of each kind that was found. The status
/// is as `privateNamesMain` says.
func judge(
  commits words: [String], in repository: String, began: ContinuousClock.Instant,
  say: (Line) -> Void
) throws -> Int32 {
  func told(_ text: String) -> String {
    "one-gate private-names: \(text) (\(seconds(since: began))s)"
  }
  let commits = try commitsNamed(by: words, in: repository)
  var look = LookAtWhatIsPublished(repository: repository)
  try look.read(commits: commits)
  let ofGitCrypt = try filesOfGitCrypt(committedBy: commits, repository: repository)
  let found = Dictionary(
    uniqueKeysWithValues: look.found.compactMap { one in one.commit.map { ($0.id, one) } })
  let inPlaintext = Dictionary(
    uniqueKeysWithValues: ofGitCrypt.ofCommits.map { ($0.commit, $0) })
  let pushed = try originHolds(
    among: commits.filter { found[$0]?.keys.isEmpty == false }, in: repository)

  var kindsFound: Set<KindOfFind> = []
  var refused: Set<String> = []
  for commit in commits {
    let keys = found[commit]?.keys ?? PlacesOfFinds()
    let files = inPlaintext[commit]?.files ?? PlacesOfFinds()
    guard let short = found[commit]?.commit?.short ?? inPlaintext[commit]?.short,
      !keys.isEmpty || !files.isEmpty
    else { continue }
    var kinds: [KindOfFind] = []
    if !keys.isEmpty { kinds.append(pushed.contains(commit) ? .pushedKey : .key) }
    if !files.isEmpty { kinds.append(.plaintext) }
    let places = (keys.first + files.first + keys.counted + files.counted)
      .map { "\($0.place.inItsCommit): \($0.what)" }
    let line =
      "\(short) \(kinds.map(\.rawValue).joined(separator: ",")): \(places.joined(separator: "; "))"
    // a path may hold a line's end, and a commit has one line
    say(.passed(onOneLineWithoutKeys(line)))
    kindsFound.formUnion(kinds)
    refused.insert(commit)
  }

  let left = commits.count - refused.count
  if left > 0 {
    let these = refused.isEmpty ? "given" : "left"
    let read = found.values.filter { one in one.commit.map { !refused.contains($0.id) } == true }
    say(
      .passed(
        told(
          (left == 1 ? "the one commit \(these)" : "each of the \(left) commits \(these)")
            + saidOfBinary(in: Array(read)) + ofGitCrypt.said(butOf: refused)
            + " \(saidThatACommitHoldsNothing)")))
  }
  if refused.isEmpty { return 0 }
  let mends = KindOfFind.allCases.filter(kindsFound.contains).map { "\($0.rawValue): \($0.mend)" }
  say(
    .failed(
      told(
        "\(refused.count) of the \(commits.count) commits given "
          + (refused.count == 1
            ? "is refused, on a line of its own" : "are refused, each on a line of its own")
          + " above, which begins with its short id and the kinds of what it holds:\n"
          + mends.joined(separator: "\n"))))
  return keyFound
}

/// What a caller does who gives no whole list, said behind what was wrong with it.
private let mendOfAListCutShort =
  "none was read, as a list that was cut short leaves out commits the push publishes: see that what lists them (git "
  + "rev-list) ended with 0 before its list is given"

/// The names of commits on `input`, one a line, read to its end. A program that failed as it listed them may have written
/// none, or ended within a line, whose beginning may name another commit as a short id: so an input with no line is refused,
/// and one whose last line has no line feed.
func commitsGiven(on input: FileHandle) throws -> [String] {
  var (words, line): ([String], [UInt8]) = ([], [])
  func end() throws {
    if line.isEmpty {
      throw Refused(
        "--commit --stdin takes a commit on each line of standard input, and line \(words.count + 1) is empty"
      )
    }
    words.append(String(decoding: line, as: UTF8.self))
    line = []
  }
  while let piece = try input.read(upToCount: bytesReadAtOnce), !piece.isEmpty {
    let parts = piece.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
    for (at, part) in parts.enumerated() {
      // each but the first stands behind a line's end
      if at > 0 { try end() }
      line += part
      if line.count > longestNameOfACommit {
        throw Refused(
          "--commit --stdin takes a commit on each line of standard input, and line \(words.count + 1) is longer than "
            + "\(longestNameOfACommit) bytes")
      }
    }
  }
  if !line.isEmpty {
    throw Refused(
      "--commit --stdin takes a commit on each line of standard input, and line \(words.count + 1), "
        + "\(String(decoding: line, as: UTF8.self)), is the last and has no line feed at its end, so it may be cut short: "
        + "\(mendOfAListCutShort), and end each line, the last too, as printf '%s\\n' does")
  }
  if words.isEmpty {
    throw Refused(
      "--commit --stdin takes a commit on each line of standard input, which holds none: \(mendOfAListCutShort), and "
        + "where a push publishes no commit do not run one-gate private-names")
  }
  return words
}

/// The id of each commit that `words` name, once and in their order. The first that names none is refused, and nothing
/// is read then.
private func commitsNamed(by words: [String], in repository: String) throws -> [String] {
  var commits: [String] = []
  var seen: Set<String> = []
  func take(_ word: String, _ answered: String) throws {
    let told = answered.split(separator: " ")
    var commit = told.count == 2 && told[1] == "commit" ? String(told[0]) : nil
    if commit == nil {
      // by a look of its own, which says why
      commit = try commitNamed(word, whichTells: "whether \(word) is a commit", in: repository)
    }
    guard let commit else {
      throw Refused("--commit takes commits, and \(word) names none here, so none was read")
    }
    if seen.insert(commit).inserted { commits.append(commit) }
  }
  // git takes what stands before either for a name of its own
  if let cut = words.first(where: { $0.contains { $0.isNewline || $0 == "\0" } }) {
    throw Refused(
      "--commit takes commits, and \(cut.replacing("\0", with: "\\0")) names none here, so none was read"
    )
  }
  try inFolder { scratch in
    let given = "\(scratch)/words"
    try write(eachLineOf: words, to: given) { "\($0)^{commit}" }
    let asked = git(["cat-file", "--batch-check=%(objectname) %(objecttype)"])
    try reading(whatIsPrintedBy: asked, in: repository, reading: given) { answers in
      for word in words {
        let answered = try answers.part(endedBy: UInt8(ascii: "\n")) ?? []
        try take(word, String(decoding: answered, as: UTF8.self))
      }
    }
  }
  return commits
}
