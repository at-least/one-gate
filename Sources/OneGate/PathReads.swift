import Foundation

/// The most bytes of files that one turn is given of a path that is read whole, each file's path counted with it. Measured on
/// parts of this repository's sources, one turn each, by the lines of the files that stood in what the reviewer's tools gave
/// it: turns of 122, 227, 234 and 476 KB each read every line, with at the most 149, 217, 183 and 337 thousand tokens in
/// mind at once. So one of the bound leaves a reviewer room to look around and to prove a point, and one of twice as much
/// more than fills a model that holds 200 thousand.
let partOfAPathBound = 250_000

/// The most commits passed over whose patches one turn is given, the newest ones; the prompt says where older ones are left out.
let patchesOfAPart = 500

/// How many turns a part is given that end with the same file unread, before it waits for someone to ask.
let turnsOfAPart = 3

/// How a turn of a part ended.
enum PartEnd: Equatable {
  /// Every file it was given was read, and so many points were raised.
  case points(Int)
  /// Its reviewer's quota was spent before its end, which says nothing of the files.
  case quotaSpent(at: String)
  /// `unread` are those of its files that were not read: of a reviewer that did not say, each it was given; nil where
  /// none was started, as by an error of OneGate's own, which says nothing of the files.
  case failed(at: String, why: String, unread: [String]?)

  var leftFilesUnread: Bool {
    if case .failed(_, _, .some) = self { true } else { false }
  }
}

/// The line of a part of a path that is read whole, in the note of the commit the path is read at:
/// `<reviewer> <model> read-part-<i>-of-<k> <path> <B> <points>`, or `failed at <time>: <why>` in place of the points, a
/// failure that left files unread with `unreadIs` and those at its end, `all` or a JSON array. A turn that a spent quota ended
/// is written as a failure for that, and read as none. An older OneGate reads it as no line of a range.
struct PartLine: Equatable {
  let reviewer: String
  enum End: Equatable {
    case points(Int)
    case quotaSpent
    case failed(at: String, unread: Unread?)
  }
  enum Unread: Equatable {
    /// Each file the turn was given.
    case all
    case files([String])
  }
  let part: RangePart
  let path: String
  let commit: String
  let end: End

  private static let unreadIs = "; not read: "
  private static func quotaIsSpent(of reviewer: String) -> String { "\(reviewer)'s quota is spent" }

  /// nil where `line` is none.
  init?(_ line: String) {
    // the path may hold blanks and words of hex digits, as `port 2 old/` does, so where it ends is told by the hash
    // behind it, whose length no such word has by chance
    guard
      let read = line.wholeMatch(
        of: /(\S+) \S+ read-part-([0-9]+)-of-([0-9]+) (.+?) ([0-9a-f]{64}|[0-9a-f]{40}) (.*)/),
      let index = Int(read.output.2), let of = Int(read.output.3),
      index >= 1, index <= of
    else { return nil }
    reviewer = String(read.output.1)
    part = RangePart(index: index, of: of)
    path = String(read.output.4)
    commit = String(read.output.5)
    let rest = read.output.6
    if let points = Int(rest), points >= 0 {
      end = .points(points)
      return
    }
    guard let failed = rest.wholeMatch(of: /failed at (\S+): (.*)/) else { return nil }
    if failed.output.2 == Self.quotaIsSpent(of: reviewer) {
      end = .quotaSpent
      return
    }
    var unread: Unread?
    if let begins = rest.range(of: Self.unreadIs) {
      let given = rest[begins.upperBound...]
      let files = try? JSONDecoder().decode([String].self, from: Data(given.utf8))
      unread = files.map(Unread.files) ?? .all
    }
    end = .failed(at: String(failed.output.1), unread: unread)
  }

  /// The line of a turn of `part` of `path` at `commit` that was given `asked` and ended as `end`.
  static func written(
    _ reviewer: Reviewer, _ part: RangePart, of path: String, at commit: String, asked: [String],
    end: PartEnd
  ) throws -> String {
    let given: String
    switch end {
    case .points(let points): given = String(points)
    case .quotaSpent(let at): given = "failed at \(at): \(quotaIsSpent(of: reviewer.name))"
    case .failed(let at, let why, let unread):
      var said = "failed at \(at): \(onOneLineWithoutKeys(why))"
      if let unread {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let files = String(decoding: try encoder.encode(unread), as: UTF8.self)
        // a path that holds a key goes into no note, and a file that is told otherwise than by its path would be lost
        let isWhole = unread.count < asked.count && onOneLineWithoutKeys(files) == files
        said += Self.unreadIs + (isWhole ? files : "all")
      }
      given = said
    }
    return
      "\(reviewer.name) \(reviewer.model) read-part-\(part.index)-of-\(part.of) \(path) \(commit) \(given)"
  }
}

/// A part of a path that is still to be read.
struct OpenPart: Equatable {
  let part: RangePart
  /// The files a turn of it is given now: those the last turn left unread, or all of the part.
  let files: [String]
  /// When its first turn is due.
  let firstDue: Date
  /// When each reviewer that failed a turn of it did so last, by its name.
  let failedAt: [String: Date]
  /// How many turns left files unread, by whichever reviewers.
  let cutShort: Int

  /// When it is due for `reviewer`: a day after its own failed turn, and at once after another's alone, as a range is
  /// (`rangeDue`).
  func due(for reviewer: String) -> Date {
    failedAt[reviewer]?.addingTimeInterval(rangeWait) ?? dueForOneThatFailedNone
  }

  /// When it is due for a reviewer that failed no turn of it.
  var dueForOneThatFailedNone: Date {
    failedAt.values.min().map { min($0, firstDue) } ?? firstDue
  }

  /// Whether it is given no turn until someone asks. Each turn is given what the one before left, so the files left now
  /// were left by each of them.
  var isGivenUp: Bool { cutShort >= turnsOfAPart }
}

/// A path whose entry of `"not-reviewed"` went, which is read once whole, each part by whichever reviewer, as it stood at the
/// end of the range that took the entry away.
struct PathBeingRead: Equatable {
  let path: String
  let commit: String
  /// The files of each part, in git's order.
  let parts: [[String]]
  let finished: Int
  /// Those that are neither finished nor ended by an entry that came back, one that went again since among them.
  let open: [OpenPart]

  /// How many parts nobody reads any more, as an entry at the default branch names files of theirs again: none whose files
  /// are all read at a later commit, by an entry of theirs that went again.
  let ended: Int
}

/// `files` in their order, split into parts of at most `bound` bytes, each file's path and a line's end counted with it. One
/// past the bound is a part by itself.
func partsOfAPath(_ files: [(path: String, bytes: Int)], atMost bound: Int = partOfAPathBound)
  -> [[String]]
{
  var parts: [[String]] = []
  var size = 0
  for file in files {
    let bytes = file.bytes + file.path.utf8.count + 1
    if parts.isEmpty || size + bytes > bound {
      parts.append([])
      size = 0
    }
    parts[parts.count - 1].append(file.path)
    size += bytes
  }
  return parts
}

/// The files that `path` holds in the tree of `commit` with their bytes, in git's order, without the paths left out of a
/// review and those that an entry of `"not-reviewed"` there names, as one that is wider or narrower than the one that went. A
/// submodule is no file.
private func filesToRead(of path: String, at commit: String, in clone: String) throws -> [(
  path: String, bytes: Int
)] {
  let entries = try pathsNotReviewed(at: commit, in: clone).entries
  let went = PathNotReviewed(path: path, why: "")
  // a tree's paths as a difference from the empty tree, as ls-tree takes no glob
  let empty = try answer(git(["hash-object", "-t", "tree", "/dev/null"]), in: clone)
  let leftOut = Set(
    try answer(
      git(
        ["diff", "--no-color", "--no-renames", "--name-only", "-z", empty, commit, "--"]
          + leftOutPathspecs(excluding: false)), in: clone
    ).split(separator: "\0").map(String.init))
  return try answer(git(["ls-tree", "-r", "-z", "-l", commit]), in: clone)
    .split(separator: "\0").compactMap { line in
      // <mode> <kind> <hash> <bytes>, a tab, and the path
      guard let tab = line.firstIndex(of: "\t") else { return nil }
      let file = String(line[line.index(after: tab)...])
      guard let bytes = line[..<tab].split(separator: " ").last.flatMap({ Int($0) }),
        went.holds(file), !leftOut.contains(file), !entries.contains(where: { $0.holds(file) })
      else { return nil }
      return (file, bytes)
    }
}

/// Where the next range begins in a clone, the entries of `"not-reviewed"` that stand at each commit it begins after, and which
/// commits of the lines reach which.
private struct WhereEntriesStand {
  let begin: WhereRangesBegin
  let entries: [(commit: String, paths: [PathNotReviewed])]
  let ancestry: Ancestry

  /// `changes` are the lines of every reviewer that tell of entries, and `commits` others that are asked about.
  init(in clone: String, _ changes: [NotReviewedLine], and commits: [String] = []) throws {
    let begin = try WhereRangesBegin(in: clone)
    self.begin = begin
    entries = try begin.excluded.map { ($0, try pathsNotReviewed(at: $0, in: clone).entries) }
    ancestry = try Ancestry(
      of: changes.filter { $0.kind != .came }.map(\.tip) + begin.counted.all + begin.excluded
        + [begin.last] + commits,
      reachedBy: begin.last, called: begin.branch, in: clone)
  }

  /// The commit that a reviewer's line gives as `given`, whole, nil where the clone lacks it or `tip` does not reach it.
  func commit(_ given: String, reachedBy tip: String) -> String? {
    ancestry.commitOnTheBranch(given).flatMap { ancestry.reaches(tip, $0) ? $0 : nil }
  }
}

/// A path whose entry of `"not-reviewed"` went, and the last commit of the range in which it did, whole.
private struct EntryThatWent: Equatable {
  let path: String
  let commit: String

  var entry: PathNotReviewed { PathNotReviewed(path: path, why: "") }
}

/// The entries that went, by every reviewer's notes, each once, and in one line how many are passed over, as of a branch that
/// never landed as it was reviewed: by the lines of the ranges that they went in, and by those of the ranges that had commits of a path passed over, where the path is
/// named no more at a commit that counts as reviewed and no line says that it went. That is where two reviewers' ranges
/// overlap: neither may both begin where the entry stands and end where it does not. Such a one is read as it stands at the first
/// such commit.
private func entriesThatWent(
  _ lines: [NotReviewedLine], in clone: String, reachedBy branch: (name: String, tip: String),
  where place: WhereEntriesStand
) throws -> (went: [EntryThatWent], said: [String]) {
  var went: [EntryThatWent] = []
  var apart: Set<String> = []
  for line in lines where line.kind == .went {
    guard let commit = place.commit(line.tip, reachedBy: branch.tip) else {
      apart.insert("\(line.tip) \(line.path)")
      continue
    }
    let one = EntryThatWent(path: line.path, commit: commit)
    if !went.contains(one) { went.append(one) }
  }
  let said =
    apart.isEmpty
    ? []
    : [
      "\(apart.count) \(apart.count == 1 ? "entry" : "entries") went from \"not-reviewed\" in commits that \(branch.name) does "
        + "not reach, so \(apart.count == 1 ? "its path is" : "their paths are") not read whole there"
    ]
  var told: Set<String> = []
  var atThoseThatCount: [String: [PathNotReviewed]]?
  // nearly all are told by an entry that stands still
  for line in lines
  where line.kind == .passedOver && told.insert("\(line.tip) \(line.path)").inserted {
    for (counted, entries) in place.entries
    where !entries.contains(where: { $0.encloses(line.path) }) {
      guard let tip = place.commit(line.tip, reachedBy: counted) else { continue }
      let all =
        try atThoseThatCount ?? entriesNotReviewed(atEachOf: place.begin.counted.all, in: clone)
      atThoseThatCount = all
      let after = place.begin.counted.all.sorted().filter { commit in
        place.ancestry.reaches(commit, tip)
          && !all[commit, default: []].contains { $0.encloses(line.path) }
      }
      let first = after.first { one in
        !after.contains { $0 != one && place.ancestry.reaches(one, $0) }
      }
      guard let first else { continue }
      // one that went after the first such commit went another time, before which the path was named again
      let isTold = went.contains {
        $0.entry.encloses(line.path) && place.ancestry.reaches($0.commit, tip)
          && ($0.commit == first || !place.ancestry.reaches($0.commit, first))
      }
      if !isTold { went.append(EntryThatWent(path: line.path, commit: first)) }
    }
  }
  return (went, said)
}

/// Whether `lines` hold a finished turn of every part of `path` at `commit`, however many those were when they were read, as
/// another version of OneGate may split it otherwise.
private func isReadWhole(_ path: String, at commit: String, lines: [PartLine]) -> Bool {
  var finished: [Int: Set<Int>] = [:]
  for line in lines where line.path == path && line.commit == commit {
    if case .points = line.end { finished[line.part.of, default: []].insert(line.part.index) }
  }
  return finished.contains { $0.value.count == $0.key }
}

/// The open ones of `parts`, by the `turns` that were had of the path, each reviewer's in their order of time, how many are
/// finished, by whichever of them, and of each other one, which has nothing left but files that are nobody's, those files.
/// The next turn of one has the files that every failed one left, whoever has it. One that a spent quota ended changes
/// nothing. A file that `isNobodys` is read by nobody.
func openParts(
  _ parts: [[String]], turns: [PartLine], firstDue: Date, isNobodys: (_ file: String) -> Bool
) -> (open: [OpenPart], finished: Int, ofNobody: [[String]]) {
  var finished = 0
  var ofNobody: [[String]] = []
  var open: [OpenPart] = []
  for (index, files) in parts.enumerated() {
    let part = RangePart(index: index + 1, of: parts.count)
    var (left, cutShort) = (files, 0)
    var failedAt: [String: Date] = [:]
    var isFinished = false
    for turn in turns where turn.part == part {
      switch turn.end {
      case .points: isFinished = true
      case .quotaSpent: continue
      case .failed(let at, let unread):
        if let at = rangeLineTime(at) { failedAt[turn.reviewer] = at }
        if unread != nil { cutShort += 1 }
        if case .files(let names)? = unread {
          let kept = left.filter(names.contains)
          // names of none of them would leave the part with nothing to read, and never finished
          if !kept.isEmpty { left = kept }
        }
      }
    }
    if isFinished {
      finished += 1
      continue
    }
    let somebodys = left.filter { !isNobodys($0) }
    if somebodys.isEmpty {
      ofNobody.append(left)
    } else {
      open.append(
        OpenPart(
          part: part, files: somebodys, firstDue: firstDue, failedAt: failedAt, cutShort: cutShort))
    }
  }
  return (open, finished, ofNobody)
}

/// The paths that are still to be read whole in `clone`, from the notes that any reviewer has fetched into
/// `reviewNotesFetched`, and what was passed over, each said as a line. A part is first due a day after its commit, as a range is. A file that an entry names again, at origin's default branch
/// or where the next range begins, is read by nobody there: once that entry goes too, its own path is read, as it stands then.
/// So is one whose entry went again since, alone or within a wider one, read there alone.
func pathsBeingRead(in clone: String) throws -> (reads: [PathBeingRead], said: [String]) {
  let noted = try linesNoted(in: clone)
  let changes = noted.compactMap { NotReviewedLine($0) }
  // before the default branch is asked for, which only a path that was passed over or went needs
  guard changes.contains(where: { $0.kind != .came }) else { return ([], []) }
  let place = try WhereEntriesStand(in: clone, changes)
  let (branch, tip) = (place.begin.branch, place.begin.last)
  let (went, said) = try entriesThatWent(
    changes, in: clone, reachedBy: (branch, tip), where: place)
  guard !went.isEmpty else { return ([], said) }
  func isAfter(_ other: String, _ commit: String) -> Bool {
    other != commit && place.ancestry.reaches(other, commit)
  }
  let lines = noted.compactMap { PartLine($0) }
  let entries = try pathsNotReviewed(at: tip, in: clone).entries
  var reads: [PathBeingRead] = []
  for one in went where !isReadWhole(one.path, at: one.commit, lines: lines) {
    let (path, commit) = (one.path, one.commit)
    let wentLater = went.filter { isAfter($0.commit, commit) }.map(\.entry)
    if wentLater.contains(where: { $0.encloses(path) }) { continue }
    // by these the range that takes the entry away says so, which one that no such commit has may never do
    let standing = place.entries.filter { isAfter($0.commit, commit) }.flatMap(\.paths)
    let parts = partsOfAPath(try filesToRead(of: path, at: commit, in: clone))
    func isNamedNow(_ file: String) -> Bool { entries.contains { $0.holds(file) } }
    let (open, finished, ofNobody) = openParts(
      parts, turns: lines.filter { $0.path == path && $0.commit == commit },
      firstDue: try timeCommitted(commit, in: clone).addingTimeInterval(rangeWait),
      isNobodys: { file in
        isNamedNow(file) || (standing + wentLater).contains { $0.holds(file) }
      })
    reads.append(
      PathBeingRead(
        path: path, commit: commit, parts: parts, finished: finished, open: open,
        ended: ofNobody.count { $0.contains(where: isNamedNow) }))
  }
  return (reads, said)
}

/// What a run says of the parts that are open, or were ended by an entry that came back, one line a path, with when the first
/// is due for `reviewers`, by the names of those whose time that is, and when for one that failed no turn of it, where that is
/// earlier.
func saidOfTheParts(of reads: [PathBeingRead], for reviewers: [String]) -> [String] {
  reads.compactMap { read in
    let count = "\(read.parts.count) part\(read.parts.count == 1 ? "" : "s")"
    let since = "\(read.path) went from \"not-reviewed\" in \(read.commit.prefix(12))"
    let isNamedAgain =
      "\(read.ended) of its \(count) \(read.ended == 1 ? "is" : "are") read by nobody, as \"not-reviewed\" names "
      + "\(read.ended == 1 ? "its" : "their") files again"
    guard !read.open.isEmpty else { return read.ended > 0 ? "\(since), and \(isNamedAgain)" : nil }
    let waiting = read.open.filter { !$0.isGivenUp }
    let givenUp = read.open.filter(\.isGivenUp)
    var said = "\(since) and is read whole as it stood there: \(read.open.count) of \(count) open"
    func time(_ date: Date) -> String { reviewTimeFormat().string(from: date) }
    if let next = waiting.flatMap({ part in reviewers.map(part.due) }).min() {
      let whose = reviewers.filter { name in waiting.contains { $0.due(for: name) == next } }
      said += ", the next due for \(whose.joined(separator: " and ")) at \(time(next))"
      if let another = waiting.map(\.dueForOneThatFailedNone).min(), another < next {
        said += ", and for a reviewer that failed no turn of it at \(time(another))"
      }
    }
    if !givenUp.isEmpty {
      said +=
        ", \(givenUp.map { "part \($0.part.index)" }.joined(separator: ", ")) only once someone asks, as "
        + "\(turnsOfAPart) turns left the same files unread: one-gate review range in the checkout, whose tip is "
        + "reviewed, gives the next open part a turn now"
    }
    return read.ended > 0 ? "\(said); \(isNamedAgain)" : said
  }
}

/// A part of a path that is read whole as one is named: the path, the commit it is read at, whole, and the part.
struct NamedPart: Equatable, Sendable {
  let path: String
  let commit: String
  let part: RangePart

  func isOf(_ read: PathBeingRead) -> Bool { read.path == path && read.commit == commit }
  func isOf(_ turn: PartLine) -> Bool {
    turn.path == path && turn.commit == commit && turn.part == part
  }
}

/// Which open parts may have a turn.
enum PartsAsked: Equatable {
  /// Those due at that time and not given up, as the timer's run gives them.
  case due(at: Date)
  /// Any, those given up after all others, as someone asks for one now.
  case anyNow
  /// That one alone, due or not and given up or not, for as long as it is open.
  case named(NamedPart)
}

/// Of the open parts that are `asked` for, the one due longest for `reviewer`.
func partDueLongest(_ reads: [PathBeingRead], _ asked: PartsAsked, for reviewer: String) -> (
  read: PathBeingRead, part: OpenPart
)? {
  let open = reads.flatMap { read in read.open.map { (read: read, part: $0) } }
  let due = open.filter { one in
    switch asked {
    case .due(let now): !one.part.isGivenUp && one.part.due(for: reviewer) <= now
    case .anyNow: true
    case .named(let named): named.isOf(one.read) && named.part == one.part.part
    }
  }
  return due.min { a, b in
    a.part.isGivenUp == b.part.isGivenUp
      ? a.part.due(for: reviewer) < b.part.due(for: reviewer) : b.part.isGivenUp
  }
}

/// The commits that changed files of a part while no reviewer was asked about them.
struct CommitsPassedOver: Equatable {
  /// The oldest range first and in each the oldest commit, `patchesOfAPart` at the most, the newest ones.
  private(set) var commits: [String] = []
  /// Whether there are older ones than those.
  private(set) var leavesOutOlder = false
  /// The starts before which the notes do not say what was reviewed.
  private(set) var notKnownBefore: [String] = []

  /// Those of the ranges that any reviewer noted for an entry that names `files`. What a path's earlier read covered is left
  /// out.
  init(
    of files: [String], in read: PathBeingRead, in clone: String,
    atMost bound: Int = patchesOfAPart
  ) throws {
    let lines = try linesNoted(in: clone)
    let changes = lines.compactMap { NotReviewedLine($0) }
    let parts = lines.compactMap { PartLine($0) }
    let place = try WhereEntriesStand(in: clone, changes, and: [read.commit])
    var readBefore: [String] = []
    for one in try entriesThatWent(
      changes, in: clone, reachedBy: (read.commit, read.commit), where: place
    ).went {
      guard one.entry.encloses(read.path), one.commit != read.commit,
        place.ancestry.reaches(read.commit, one.commit),
        isReadWhole(one.path, at: one.commit, lines: parts)
      else { continue }
      readBefore.append(one.commit)
    }
    for start in place.begin.counted.first
    where place.ancestry.reaches(read.commit, start)
      && !readBefore.contains(where: { place.ancestry.reaches($0, start) })
    {
      notKnownBefore.append(start)
    }
    var ranges: [(entry: PathNotReviewed, excluded: [String], tip: String)] = []
    for line in changes where line.kind == .passedOver {
      guard let tip = place.commit(line.tip, reachedBy: read.commit) else { continue }
      ranges.append((PathNotReviewed(path: line.path, why: ""), line.excluded, tip))
    }
    let timed = try ranges.map { (range: $0, at: try timeCommitted($0.tip, in: clone)) }
    // from the newest back, until there are enough
    var newestFirst: [String] = []
    for (range, _) in timed.sorted(by: { $0.at > $1.at }) {
      let named = files.filter(range.entry.holds)
      guard !named.isEmpty else { continue }
      let found = try answer(
        git(
          [
            // each commit that changed one, on every side of a merge, and a merge that took it from none of its parents
            "--literal-pathspecs", "log", "--full-history", "--topo-order", "--format=%H",
            "--max-count=\(bound + 1)", range.tip,
          ] + (range.excluded + readBefore).map { "^\($0)" } + ["--"] + named), in: clone)
      for commit in found.split(separator: "\n").map(String.init)
      where !newestFirst.contains(commit) {
        if newestFirst.count == bound { leavesOutOlder = true } else { newestFirst.append(commit) }
      }
      if leavesOutOlder { break }
    }
    commits = newestFirst.reversed()
  }
}
