import Foundation

/// A line of a reviewer's notes that bears on its ranges, as R2 reads them: the old program's
/// `<reviewer> <model> range <A>[,<A>…]..<B> <points>`, the same with `range-part-<i>-of-<k>` for each part of one
/// range, either with `failed: <why>` in place of the points, R2's own `<reviewer> <model> range <A>[,<A>…]..<B>
/// failed at <time>: <why>`, by the words of `whyAtTheBound` for one that OneGate ended at its bound, and R2's
/// `<reviewer> <model> start <B>`, where a repository's ranges begin when it had no
/// finished line. `range-linux` and `range-macos` in the place of `range` are those of a review of one system's files, in a
/// repository whose gate runs on both or on macOS alone. A plan's line, and any other, is none.
struct RangeLine: Equatable {
  let reviewer: String
  let model: String
  /// The system whose files were reviewed: nil for a line that says it of each, as every start does.
  let system: GateSystem?
  /// The commits whose history the range leaves out: empty for a start line.
  let excluded: [String]
  /// The range's last commit, B.
  let tip: String
  /// The part `range-part-<i>-of-<k>` of the old program, nil for a whole range or a start.
  let part: RangePart?
  let end: RangeLineEnd

  /// The line read, nil where it is no range's line.
  init?(_ line: String) {
    let words = line.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
    guard words.count >= 4 else { return nil }
    reviewer = words[0]
    model = words[1]
    if words[2] == "start", words.count == 4, isAHash(words[3]) {
      system = nil
      excluded = []
      tip = words[3]
      part = nil
      end = .start
      return
    }
    if words[2] == "range" {
      (system, part) = (nil, nil)
    } else if let named = GateSystem.allCases.first(where: { words[2] == wordOfARange(for: $0) }) {
      (system, part) = (named, nil)
    } else if let found = words[2].wholeMatch(of: /range-part-([0-9]+)-of-([0-9]+)/),
      let index = Int(found.output.1), let of = Int(found.output.2), index >= 1, index <= of
    {
      (system, part) = (nil, RangePart(index: index, of: of))
    } else {
      return nil
    }
    let ends = words[3].components(separatedBy: "..")
    guard words.count >= 5, ends.count == 2, isAHash(ends[1]) else { return nil }
    let excluded = ends[0].split(separator: ",", omittingEmptySubsequences: false).map(String.init)
    guard excluded.allSatisfy(isAHash) else { return nil }
    self.excluded = excluded
    tip = ends[1]
    let rest = words[4...].joined(separator: " ")
    if words.count == 5, let points = Int(words[4]), points >= 0, words[4].allSatisfy(\.isASCII) {
      end = .points(points)
    } else if let failed = rest.wholeMatch(of: /failed(?: at (\S+))?: (.*)/) {
      let why = String(failed.output.2)
      let time = failed.output.1.map(String.init)
      if let time, let minutes = minutesOfTheBound(in: why) {
        end = .atTheBound(at: time, minutes: minutes)
      } else {
        end = why == "\(reviewer)'s quota is spent" ? .quotaSpent : .failed(at: time, why: why)
      }
    } else {
      return nil
    }
  }
}

extension RangeLine {
  var range: NamedRange { NamedRange(excluded: excluded, tip: tip) }

  /// Whether it says anything of the files of `system`.
  func applies(to system: GateSystem) -> Bool { self.system == nil || self.system == system }
}

/// The word of a range's line that says what was reviewed: every file, or those of `system` alone.
private func wordOfARange(for system: GateSystem?) -> String {
  system.map { "range-\($0.reviewName)" } ?? "range"
}

/// `lines` without those of ranges that were reviewed on the other system alone, by which nothing is told of `system`: what
/// one of the two finished, failed at or came to its bound with neither counts for the other nor delays it.
func lines(_ lines: [String], thatBearOn system: GateSystem) -> [String] {
  lines.filter { RangeLine($0)?.applies(to: system) ?? true }
}

/// Why a range's review failed that OneGate ended at its bound, as its line says it: no reviewer's failure is said by these
/// words, which are OneGate's own as every one's are, and an older OneGate reads them as those of any other failure.
private func whyAtTheBound(of minutes: Int) -> String {
  "OneGate ended the review at its bound of \(minutes) minutes, before the range was read whole"
}

private func minutesOfTheBound(in why: String) -> Int? {
  guard let given = why.firstMatch(of: /bound of ([0-9]+) minutes/),
    let minutes = Int(given.output.1)
  else { return nil }
  return why == whyAtTheBound(of: minutes) ? minutes : nil
}

/// The part `i` of `k` of one range that the old program reviewed in parts.
struct RangePart: Equatable, Sendable {
  let index: Int
  let of: Int
}

/// How a range's line ended: its count of points, a failure with the time R2 noted (nil in the old program's lines,
/// which noted none) and why, its end by OneGate at the bound of a review, its reviewer's spent quota, which was noted as a
/// failure once and is no more, or the start
/// of a repository's ranges.
enum RangeLineEnd: Equatable {
  case points(Int)
  case quotaSpent
  case failed(at: String?, why: String)
  case atTheBound(at: String, minutes: Int)
  case start
}

/// A commit's hash as a line gives it: 7 to 40 hexadecimal digits, or to 64 in a repository of SHA-256 ids, of lower case,
/// as git prints them.
func isAHash(_ word: String) -> Bool {
  (7...64).contains(word.count) && word.allSatisfy { $0.isHexDigit && !$0.isUppercase }
}

/// Whether it is one that is given whole, of either kind of ids.
func isAWholeHash(_ word: String) -> Bool { [40, 64].contains(word.count) && isAHash(word) }

/// How many times one range that cannot be cut smaller comes to the bound of its review before it is given to no reviewer any
/// more.
let triesAtTheBound = 2

/// A range that is given to nobody any more (`rangesPassedOver`), and the reviewers that it did it with, in the order of the lines.
struct RangePassedOver: Equatable {
  let range: NamedRange
  let reviewers: [String]
}

/// The lines of `lines` by which `range` came to its bound, each once however often it stands, as two machines may both note
/// the end of a review whose run ended before it did.
private func ends(atTheBoundOf range: NamedRange, in lines: [String]) -> Set<String> {
  Set(
    lines.filter { line in
      guard let read = RangeLine(line), read.part == nil, case .atTheBound = read.end else {
        return false
      }
      return read.range.isTheSame(as: range)
    })
}

/// The ranges that came to their bound `triesAtTheBound` times, the same commits before them and the same tip, by whichever
/// reviewers, and that cannot be cut smaller, as `canBeCut` says of each that came to it so often: no smaller one can take the
/// place of such a range, so the ranges go on after it, though nobody has read it whole at any time. The count says nothing
/// alone, as two reviewers, or two machines at once, may each have come to the bound once with one that holds many commits.
func rangesPassedOver(
  lines all: [String], for system: GateSystem = .linux, canBeCut: (NamedRange) throws -> Bool
) rethrows -> [RangePassedOver] {
  let lines = lines(all, thatBearOn: system)
  var tried: [(range: NamedRange, reviewers: [String])] = []
  for line in lines {
    guard let read = RangeLine(line), read.part == nil, case .atTheBound = read.end else {
      continue
    }
    let at = tried.firstIndex { $0.range.isTheSame(as: read.range) } ?? tried.endIndex
    if at == tried.endIndex { tried.append((read.range, [])) }
    if !tried[at].reviewers.contains(read.reviewer) { tried[at].reviewers.append(read.reviewer) }
  }
  return try tried.filter {
    try ends(atTheBoundOf: $0.range, in: lines).count >= triesAtTheBound && !canBeCut($0.range)
  }.map { RangePassedOver(range: $0.range, reviewers: $0.reviewers) }
}

/// Which of `read` say together that the reviewer of the one at `index` finished its range, in their order: that one alone of a
/// whole range, and of one in parts the first line of each part. nil where it finished none, or a part of it is missing.
private func linesThatFinishARange(with index: Int, of read: [RangeLine]) -> [Int]? {
  let line = read[index]
  guard case .points = line.end else { return nil }
  guard let part = line.part else { return [index] }
  var ofParts: [Int: Int] = [:]
  for (at, other) in read.enumerated() {
    guard case .points = other.end, other.reviewer == line.reviewer, other.range == line.range,
      let its = other.part, its.of == part.of, ofParts[its.index] == nil
    else { continue }
    ofParts[its.index] = at
  }
  return ofParts.count == part.of ? ofParts.values.sorted() : nil
}

/// A range that nobody is to read again, as its lines give it, each once: one that a reviewer finished, one whose every part
/// one reviewer finished, or one of `passedOver`, which are given to nobody any more (`rangesPassedOver`). Any other failed range is none, nor is
/// one whose reviewer's quota was spent, so its commits are in the next range. Whether it counts is told by the commits it
/// begins after (`CountedCommits`).
func rangesFinished(
  lines all: [String], for system: GateSystem = .linux, passedOver: [RangePassedOver]
) -> [NamedRange] {
  let read = lines(all, thatBearOn: system).compactMap { RangeLine($0) }
  var finished: [NamedRange] = []
  for (index, line) in read.enumerated() {
    let isFinished =
      switch line.end {
      case .points: linesThatFinishARange(with: index, of: read) != nil
      case .atTheBound: passedOver.contains { line.range.isTheSame(as: $0.range) }
      case .start, .failed, .quotaSpent: false
      }
    if isFinished, !finished.contains(where: line.range.isTheSame) { finished.append(line.range) }
  }
  return finished
}

/// The line R2 notes on B for a range of `reviewer`, which `RangeLine` reads back: its count of points, or `failed at
/// <time>: <why>`; nil for a spent quota, which says nothing of the commits and is noted nowhere. `system` is the one that it
/// names (`RangeDivision.notedSystem`).
func rangeNoteLine(
  _ reviewer: Reviewer, excluded: [String], tip: String, end: RangeReviewEnd,
  for system: GateSystem? = nil
) -> String? {
  let given =
    switch end {
    case .points(let points): String(points)
    case .quotaSpent: String?.none
    case .failed(let at, let why):
      "failed at \(at): " + onOneLineWithoutKeys(why)
    case .atTheBound(let at, let minutes): "failed at \(at): " + whyAtTheBound(of: minutes)
    }
  guard let given else { return nil }
  return
    "\(reviewer.name) \(reviewer.model) \(wordOfARange(for: system)) "
    + "\(excluded.joined(separator: ","))..\(tip) \(given)"
}

/// The line R2 notes on a repository's default branch's tip where no line of any reviewer counts there: the ranges begin
/// after it, and the history before it waits for someone to ask.
func rangeStartLine(_ reviewer: Reviewer, tip: String) -> String {
  "\(reviewer.name) \(reviewer.model) start \(tip)"
}

/// How a range's review ended, in OneGate's words, a failure with the time it is noted at, `2026-12-21T00:44:05+0800`, and
/// one that OneGate ended at the bound of a review with that and the bound's minutes.
enum RangeReviewEnd: Equatable {
  case points(Int)
  case quotaSpent
  case failed(at: String, why: String)
  case atTheBound(at: String, minutes: Int)
}

/// A day: how long a range that one review can still take more commits into waits for them, and how long a range whose review
/// failed waits to be tried again.
let rangeWait: TimeInterval = 24 * 60 * 60

/// When a range is due. One that is `full`, as more commits wait than one review takes, waits for none and is due from its
/// first commit's time on, so that of several the one that waits longest is first. Any other is due once its first commit's
/// or its tip's committer time is `rangeWait` old, the older of the two
/// (committer times need not grow along a history), as no commit then came on top for a day or the range waited a day.
/// Where the reviewer failed on the range's tip itself, `failedOnTipAt`, it is due for it `rangeWait` after that, as only a
/// new tip or a day tries a failed review again; where another did alone, `anotherFailedOnTipAt`, it is due at once, as the
/// range had its turn. So one that each reviewer failed is due again a day after the first of those failures. The old
/// program's failed lines give no time, and a line of a spent quota tells of no failure: by neither does it wait.
func rangeDue(
  firstCommitted: Date, tipCommitted: Date, failedOnTipAt: Date?, anotherFailedOnTipAt: Date?,
  isFull: Bool
) -> Date {
  if let failedOnTipAt { return failedOnTipAt.addingTimeInterval(rangeWait) }
  if isFull { return firstCommitted }
  let due = min(firstCommitted, tipCommitted).addingTimeInterval(rangeWait)
  return anotherFailedOnTipAt.map { min($0, due) } ?? due
}

/// The time of a line R2 noted, nil where it is none.
func rangeLineTime(_ given: String) -> Date? { reviewTimeFormat().date(from: given) }

/// The most commits one review is given by a reviewer whose entry of the machine's file gives no number of its own
/// (`Reviewer.rangeCommits`): a range too large for its turn would fail each day, and be larger each time.
let rangeCommitsBound = 50

/// The range of a clone that nobody has reviewed, as `rangeToReview` cuts it for one reviewer.
struct ReviewRange: Equatable {
  /// What holds its commits: origin's default branch, `refs/remotes/origin/<name>`, and of a range of another branch its own
  /// last commit, as that branch may be gone before the review ends.
  let branch: String
  /// The range's last commit, B, whole: the branch's tip, or where more commits wait than its reviewer has in one range, the last
  /// commit of the branch's own line (its first parents) that no more than those lead to.
  let tip: String
  /// The commits that count and that no other of them reaches, whole (`CountedCommits`): A, or the A's.
  let excluded: [String]
  /// The commits of the range, the oldest first.
  let commits: [String]
  /// When it is due for that reviewer (`rangeDue`).
  let due: Date
  /// When each reviewer that failed on its tip did so last, by its name.
  let failedOnTip: [String: Date]
  /// All that wait after those that are reviewed: the range's and what later ones will hold, and since when.
  let behind: CommitsBehind

  var named: NamedRange { NamedRange(excluded: excluded, tip: tip) }

  /// `<A>[,<A>…]..<B>`
  var words: String { named.words }
}

/// How many commits of a repository nobody has reviewed, and the committer time of the first of them.
struct CommitsBehind: Equatable, Sendable {
  let commits: Int
  let since: Date
}

/// A range as one is named: the commits that it begins after, and its last.
struct NamedRange: Equatable, Sendable {
  let excluded: [String]
  let tip: String

  /// `<A>[,<A>…]..<B>`
  var words: String { "\(excluded.joined(separator: ","))..\(tip)" }

  /// In whatever order the commits before it are given.
  func isTheSame(as other: NamedRange) -> Bool {
    tip == other.tip && Set(excluded) == Set(other.excluded)
  }
}

extension NamedRange {
  /// `words` read back, as the header of a finding has them: nil where they name no range.
  init?(words: String) {
    // as a line of a review that finished, whose reviewer and model say nothing of the range
    guard !words.contains(" "), let line = RangeLine("- - range \(words) 0") else { return nil }
    self = line.range
  }
}

/// Which range of a clone a reviewer has its turn of.
enum RangeAsked: Equatable {
  /// The one that `rangeToReview` finds, where a time is given only once it is due by then.
  case next(dueAt: Date?)
  /// That one alone, due or not, for as long as it is still to be made (`rangeNamed`).
  case named(NamedRange)
}

/// What `rangeNamed` found in a clone.
enum RangeNamed: Equatable {
  case toBeMade(ReviewRange)
  case noLonger(why: String)
}

/// What `rangeToReview` found in a clone.
enum RangeFound: Equatable {
  /// No line of any reviewer counts on the default branch: the ranges begin after this tip, which a start line is to be
  /// noted on.
  case start(tip: String)
  /// The default branch's tip is reviewed already.
  case reviewed(tip: String)
  /// The default branch's tip ends a range that nobody is given any more (`rangesPassedOver`): nothing waits, and it is not
  /// reviewed.
  case passedOver(tip: String)
  /// Commits wait, and by the machine's file the reviewer may not have the first of them that can be read alone.
  case notIts(StepNotGiven, behind: CommitsBehind)
  case range(ReviewRange)
}

/// Every line that a reviewer noted on a commit of the clone's repository in its own ref, as `fetchForReviews` fetched them,
/// each reviewer's together: of every ref that origin has, one that no machine's file names any more too, so that two machines
/// with other files read the same.
func linesNoted(in clone: String) throws -> [String] {
  try answer(git(["for-each-ref", "--format=%(refname)", reviewNotesFetched]), in: clone)
    .split(separator: "\n").flatMap { ref in
      let its = "\(ref.dropFirst(reviewNotesFetched.count)) "
      return try lines(ofTheNotesIn: String(ref), of: clone).filter { $0.hasPrefix(its) }
    }
}

/// Every line of the notes that `ref` holds: none where it holds no note any more, or blank ones alone.
private func lines(ofTheNotesIn ref: String, of clone: String) throws -> [String] {
  // whatever a user's settings and attributes say: a line with its number before it is read as no line of a reviewer's, and
  // a note taken for binary has none, so that the ranges would begin anew at the tip, past the commits that wait
  let words = git([
    "grep", "--no-color", "--no-line-number", "--no-column", "--basic-regexp", "--text", "-h", "-e",
    ".", ref,
  ])
  let (end, lines, errors) = try attempt(words, in: clone)
  // git grep ends with 1 where no line matches, and so it does, with an error said, where a note's object is not there
  if end == .exited(1), lines.isEmpty, errors.isEmpty { return [] }
  guard end == .exited(0) else {
    throw Refused(
      "\(why(errors))\n\(named(words)) over \(ref) in \(clone) ended with \(end.whatHappened)",
      end: end)
  }
  return lines.split(separator: "\n").map(String.init)
}

/// What mends a clone that lacks a thing git was asked of, a sentence of its own on the last line of a refusal. A partial
/// clone lacks what it did not fetch yet, in which git fsck finds no fault: it asks origin for each thing as it is read.
func mendOfWhatIsLacking(in clone: String) throws -> String {
  try isAPartialClone(clone)
    ? "this is a partial clone, which asks origin for what it lacks as it is read, and origin did not give this: git "
      + "fetch origin there says whether it answers: mend that, then run the command again"
    : mendOfWhatNoOriginPromised
}

/// What mends a clone, a partial one too, whose git says that an object is missing and ends with 0. Of an object that origin
/// promised, git ends with 128 where origin does not give it. So this one is lost, or git takes no remote for one that
/// promised it, and git fetch, which ends with 0 then, does not bring it: git fsck names it.
let mendOfWhatNoOriginPromised =
  "git fsck run there names what the clone lacks: mend that, or clone it again, then run the command again"

/// What `work` answers, in which git reads objects of `clone`. Where git ends with a failure of its own, as where origin does
/// not give what a partial clone lacks, it is refused as `what`, which is not known then, with git's words and the mend.
func sayingWhatMends<Made>(
  _ clone: String, whereItIsNotKnown what: String, _ work: () throws -> Made
) throws -> Made {
  do {
    return try work()
  } catch let refused as Refused {
    try refuseIfInterrupted()
    guard refused.isOfTheProgramItself else { throw refused }
    throw Refused(
      "\(what) is not known, as \(refused)\n\(try mendOfWhatIsLacking(in: clone))", end: refused.end
    )
  }
}

/// Whether git asks a remote for what `clone` lacks, by the settings that git goes by: a promisor that is true, whatever
/// else one says, a filter, or the extension. A promisor that is false makes no partial clone, nor does one that is no
/// boolean, at which git itself stops and names it.
func isAPartialClone(_ clone: String) throws -> Bool {
  let promisors = try answerWhereItPasses(
    git(["config", "--type=bool", "--get-regexp", #"^remote\..*\.promisor$"#]), in: clone)
  if promisors?.split(separator: "\n").contains(where: { $0.hasSuffix(" true") }) == true {
    return true
  }
  return try answerWhereItPasses(
    git([
      "config", "--get-regexp", #"^(remote\..*\.partialclonefilter|extensions\.partialclone)$"#,
    ]), in: clone) != nil
}

/// The commit `name` names, whole, nil where it names none that `clone` holds: the one way a commit is looked up, for a
/// command that is given one too. What git warns of beside the commit is no part of it. Where git cannot read the commit,
/// or tells of a fault that may be why it finds none, that is no such answer, and is refused with `what` as what is not
/// known and with git's words. The name of a file's or a tree's object is refused as that, as nothing is wrong with the clone
/// then.
func commitNamed(_ name: String, whichTells what: String, in clone: String) throws
  -> String?
{
  let (end, commit, errors) = try attempt(
    git(["rev-parse", "--verify", "--quiet", "\(name)^{commit}"]), in: clone)
  if end == .exited(0) { return commit }
  let named = try answerWhereItPasses(
    git(["rev-parse", "--verify", "--quiet", "\(name)^{}"]), in: clone)
  if let named, !named.isEmpty,
    let kind = try answerWhereItPasses(git(["cat-file", "-t", named]), in: clone), kind != "commit"
  {
    throw Refused(
      "\(name) names a \(kind) in \(clone), and no commit: give the id of a commit, as git log names them"
    )
  }
  var why = "git rev-parse ended with \(end.whatHappened): \(errors)"
  // of a name of nothing it ends with 1 and prints nothing, and so it does of a ref that stands and its commit does not
  if end == .exited(1), errors.isEmpty {
    let ref = try answerWhereItPasses(
      git(["rev-parse", "--verify", "--quiet", "--symbolic-full-name", name]), in: clone)
    guard let ref, !ref.isEmpty else { return nil }
    why = "the ref stands there and its commit does not: \(ref)"
  }
  throw Refused(
    "\(what) is not known in \(clone), as \(why)\n\(try mendOfWhatIsLacking(in: clone))")
}

/// Whether `tip`, which a refusal calls `name`, reaches `commit`, both of them commits that `clone` holds (`commitNamed`).
func isReached(_ commit: String, by tip: String, called name: String, in clone: String) throws
  -> Bool
{
  let (end, text) = try attemptInOneLog(
    git(["merge-base", "--is-ancestor", commit, tip]), in: clone)
  switch end {
  case .exited(0): return true
  case .exited(1): return false
  default:
    throw Refused(
      "whether \(name) reaches \(commit.prefix(12)) is not known in \(clone), as git merge-base --is-ancestor ended with "
        + "\(end.whatHappened): \(text)\n\(try mendOfWhatIsLacking(in: clone))")
  }
}

/// When git committed `commit`.
func timeCommitted(_ commit: String, in clone: String) throws -> Date {
  let given = try answer(git(["show", "-s", "--format=%ct", commit]), in: clone)
  guard let seconds = TimeInterval(given) else {
    throw Refused("git show -s --format=%ct \(commit) gave \(given), which is no time in seconds")
  }
  return Date(timeIntervalSince1970: seconds)
}

/// Origin's default branch as `clone` knows it, `refs/remotes/origin/<name>`, and its last commit, whole. Refused where
/// refs/remotes/origin/HEAD names a ref that is gone too, as a fetch that prunes leaves it once the branch was renamed, and,
/// with another mend, where git cannot read the one or the other (`isThere(ref:)`).
func defaultBranch(of clone: String) throws -> (branch: String, tip: String) {
  func unknown(_ why: String) -> Refused {
    Refused(
      "\(clone) does not know origin's default branch, as refs/remotes/origin/HEAD names \(why): set it with git remote "
        + "set-head origin --auto, then run the command again")
  }
  let link = "refs/remotes/origin/HEAD"
  let isThere = try isThere(
    ref: link, in: clone, asking: "origin's default branch in \(clone)")
  let head = try refMeant(by: link, in: clone)
  guard head != link, head.hasPrefix("refs/remotes/origin/") else { throw unknown("none") }
  let last = "the last commit of \(head)"
  if isThere, let tip = try commitNamed(head, whichTells: last, in: clone) { return (head, tip) }
  throw unknown("\(head), which is gone there")
}

/// Which commits of a branch count as reviewed, by the lines of every reviewer: a line counts only once all before it does, so
/// that the start of a reviewer that is newer, or its range behind a gap, hides no commit that nobody read.
///
/// The first are the starts that reach no other start. Then each finished range counts whose every A is reached by a commit
/// that counts, until none is added. The old program noted no start, and ranges of branches that were not merged: a finished
/// range is taken for a start's like, by its B, where there is no start on the branch, or where one of the first starts
/// reaches it, as that is of a reviewer that began later. A start that reaches another says nothing of it: what was merged
/// between the two, as a side branch that began before the first, holds commits that nobody read. What is counted so was read, or
/// stands before the first line of all, of which nobody was asked. At worst commits are read twice.
struct CountedCommits: Equatable {
  /// Those that the first of all lines are of: what was reviewed before them the notes do not say.
  let first: [String]
  /// Those of the start lines on the branch, whole, whether they count or not.
  let starts: [String]
  /// Every one, whole.
  let all: [String]
  /// What counts for nothing. How many commits of lines the clone lacks or `tip` does not reach is one line: the old program
  /// noted every branch, and a branch that never lands as it was reviewed leaves such a line for good. Each range before which
  /// commits stand that nobody read is a line of its own.
  let said: [String]
  /// The ranges that are given to nobody any more, whether they count or not.
  let passedOver: [RangePassedOver]

  /// Of the clone that has `tip` as the last commit of `branch`, for the reviews of `system`.
  init(
    lines all: [String], in clone: String, branch: String, tip: String,
    for system: GateSystem = .linux
  ) throws {
    let lines = OneGate.lines(all, thatBearOn: system)
    var said: [String] = []
    let read = lines.compactMap { RangeLine($0) }
    let ancestry = try Ancestry(
      of: read.flatMap { $0.range.excluded + [$0.tip] }, reachedBy: tip, called: branch, in: clone)
    var (gone, apart): (Set<String>, Set<String>) = ([], [])
    /// The last commit of a line, whole, and nil, which is counted, where it is passed over.
    func lastCommit(_ given: String) -> String? {
      if let commit = ancestry.commitOnTheBranch(given) { return commit }
      if let commit = ancestry.commit(given) { apart.insert(commit) } else { gone.insert(given) }
      return nil
    }
    var starts: [String] = []
    for line in read where line.end == .start {
      if let start = lastCommit(line.tip), !starts.contains(start) { starts.append(start) }
    }
    /// One finished range: `after` are its A's that the branch reaches, whole, all of them where `isWhole`.
    struct Finished {
      let range: NamedRange
      let after: [String]
      let isWhole: Bool
      let tip: String
    }
    var finished: [Finished] = []
    let passedOver = try rangesPassedOver(lines: lines, for: system) {
      try canBeCut($0, of: branch, endingAt: tip, in: clone)
    }
    for range in rangesFinished(lines: lines, for: system, passedOver: passedOver) {
      guard let last = lastCommit(range.tip) else { continue }
      let after = range.excluded.compactMap { ancestry.commitOnTheBranch($0) }
      finished.append(
        Finished(
          range: range, after: after, isWhole: after.count == range.excluded.count, tip: last))
    }
    let passed = gone.count + apart.count
    if passed > 0 {
      said.append(
        "\(passed) commit\(passed == 1 ? "" : "s") on which reviewers noted a start or a finished range count\(passed == 1 ? "s" : "") "
          + "for nothing, as \(branch) does not reach \(passed == 1 ? "it" : "them"), as after a rebase or of a branch that did "
          + "not land"
          + (gone.isEmpty
            ? ""
            : ": \(gone.count) of them \(gone.count == 1 ? "is" : "are") in this clone no more"))
    }
    func reaches(_ one: String, _ other: String) -> Bool {
      one != other && ancestry.reaches(one, other)
    }
    // one that begins right after another's end reaches that
    let ends = Set(starts + finished.map(\.tip))
    var roots = starts
    for one in finished where !roots.contains(one.tip) {
      let isBehindAnother =
        one.after.count == 1 && one.after[0] != one.tip
        && ends.contains(one.after[0])
      if !isBehindAnother { roots.append(one.tip) }
    }
    let firstStarts = starts.filter { one in !starts.contains { reaches(one, $0) } }
    var first: [String] = []
    for root in roots where !roots.contains(where: { reaches(root, $0) }) {
      if starts.isEmpty || starts.contains(root)
        || firstStarts.contains(where: { reaches($0, root) })
      {
        first.append(root)
      }
    }
    var all = first
    var before = Set(first)
    var left = finished
    func takeThoseThatBeginAfterThem() {
      var isAdded = true
      while isAdded {
        isAdded = false
        left.removeAll { one in
          guard one.isWhole, one.after.allSatisfy(before.contains) else { return false }
          isAdded = true
          before.insert(one.tip)
          if !all.contains(one.tip) { all.append(one.tip) }
          return true
        }
      }
    }
    takeThoseThatBeginAfterThem()
    var isAdded = true
    while isAdded, !left.isEmpty {
      isAdded = false
      for commit in Set(left.filter(\.isWhole).flatMap(\.after)).subtracting(before).sorted()
      where all.contains(where: { ancestry.reaches($0, commit) }) {
        isAdded = true
        before.insert(commit)
      }
      if isAdded { takeThoseThatBeginAfterThem() }
    }
    for one in left where !all.contains(one.tip) {
      said.append(
        "the range \(one.range.words) is finished and does not count, as commits before it stand that nobody finished: "
          + "they are in the next range")
    }
    (self.first, self.starts, self.all) = (first, starts, all)
    (self.said, self.passedOver) = (said, passedOver)
  }
}

/// The commits of `range`, nil where `clone` holds one of those it begins after or its last no more, or `tip`, which a refusal
/// calls `name`, does not reach it, as of a branch that was rewritten since.
func commits(of range: NamedRange, reachedBy tip: String, called name: String, in clone: String)
  throws -> Set<String>?
{
  for given in range.excluded + [range.tip] {
    let asked = "whether \(given.prefix(12)) of the line of a range is a commit"
    guard let commit = try commitNamed(given, whichTells: asked, in: clone),
      try isReached(commit, by: tip, called: name, in: clone)
    else { return nil }
  }
  let words = git(["rev-list", range.tip] + range.excluded.map { "^\($0)" })
  return Set(try answer(words, in: clone).split(separator: "\n").map(String.init))
}

/// Whether a range that begins where `range` does can end before it, as `WhereRangesBegin.next` cuts them: its last commit's
/// own line (its first parents) holds another commit after those it begins after. One of a single commit cannot, nor one whose
/// first commit of that line merges all the others. Taken for one that can is a range that the clone does not hold whole on
/// `branch`, whose last commit is `tip`: nothing says of it that it could not have been smaller.
func canBeCut(_ range: NamedRange, of branch: String, endingAt tip: String, in clone: String) throws
  -> Bool
{
  guard try commits(of: range, reachedBy: tip, called: branch, in: clone) != nil else {
    return true
  }
  let line = try answer(
    git(
      ["rev-list", "--first-parent", "--max-count=2", range.tip] + range.excluded.map { "^\($0)" }),
    in: clone)
  return line.split(separator: "\n").count > 1
}

/// What becomes of the commits of a range whose review came to its bound now.
enum WhatFollowsTheBound: Equatable {
  /// Every reviewer has smaller ranges of them (`WhereRangesBegin.mostCommits`).
  case smallerRanges
  /// The same range is given to a reviewer once more, as it cannot be cut smaller.
  case theSameRange
  /// Nobody is given the range any more (`rangesPassedOver`).
  case nobody
}

/// On what a range stands, by which it is told what becomes of its commits.
enum WhereARangeStands: Equatable {
  /// On origin's default branch, whose next ranges take what its review does not read.
  case onTheDefaultBranch(followsTheBound: WhatFollowsTheBound)
  /// On those branches of origin, by their names, which each end at its last commit and that the default branch does not hold.
  case onBranches([String])

  /// The names of those branches, a blank between two, as no branch's name holds one: nil on the default branch.
  var branches: String? {
    guard case .onBranches(let names) = self else { return nil }
    return names.joined(separator: " ")
  }

  /// `branches` as a sentence names them.
  var ofItsBranches: String? {
    guard case .onBranches(let names) = self else { return nil }
    return "the branch\(names.count == 1 ? "" : "es") \(names.joined(separator: " and "))"
  }
}

/// Where the next range of a clone begins for the reviews of one system, whoever makes them, and how far it can go.
struct WhereRangesBegin {
  let clone: String
  let system: GateSystem
  let branch: String
  /// The last commit of `branch`.
  let last: String
  /// The lines of every reviewer's notes, but for those of ranges reviewed on the other system alone.
  let lines: [String]
  /// The commits that the next range begins after: empty where no line counts.
  let excluded: [String]
  let counted: CountedCommits

  /// By the notes fetched into `reviewNotesFetched`.
  init(in clone: String, for system: GateSystem = .linux) throws {
    try self.init(
      in: clone, for: system, by: OneGate.lines(try linesNoted(in: clone), thatBearOn: system))
  }

  /// By those lines alone that count for both systems.
  init(ofBothSystemsIn clone: String) throws {
    let lines = try linesNoted(in: clone).filter { RangeLine($0)?.system == nil }
    try self.init(in: clone, for: .linux, by: lines)
  }

  private init(in clone: String, for system: GateSystem, by lines: [String]) throws {
    self.clone = clone
    self.system = system
    self.lines = lines
    (branch, last) = try defaultBranch(of: clone)
    counted = try CountedCommits(lines: lines, in: clone, branch: branch, tip: last, for: system)
    excluded =
      counted.all.isEmpty
      ? []
      : try answer(git(["merge-base", "--independent"] + counted.all), in: clone)
        .split(separator: "\n").map(String.init).sorted()
  }

  /// The commits after those up to `commit`, the oldest first.
  func waiting(upTo commit: String) throws -> [String] {
    try answer(
      git(["rev-list", "--reverse", "--topo-order", commit] + excluded.map { "^\($0)" }), in: clone
    ).split(separator: "\n").map(String.init)
  }

  /// The commits after those up to `last`, by the commits of its own line (its first parents), the oldest first, at each of
  /// which a range can end: each with those that it merges, the oldest first and itself the last.
  func steps() throws -> [[String]] {
    let lines = try answer(
      git(
        ["rev-list", "--reverse", "--topo-order", "--parents", last] + excluded.map { "^\($0)" }),
      in: clone
    ).split(separator: "\n").map { $0.split(separator: " ").map(String.init) }
    var left = Dictionary(uniqueKeysWithValues: lines.map { ($0[0], $0.dropFirst()) })
    var line: [String] = []
    var next: String? = last
    while let commit = next, let parents = left[commit] {
      line.append(commit)
      next = parents.first
    }
    let place = Dictionary(
      uniqueKeysWithValues: lines.enumerated().map { ($0.element[0], $0.offset) })
    return line.reversed().map { end in
      var step: [String] = []
      var reached = [end]
      while let commit = reached.popLast() {
        guard let parents = left.removeValue(forKey: commit) else { continue }
        step.append(commit)
        reached += parents
      }
      return step.sorted { place[$0, default: 0] < place[$1, default: 0] }
    }
  }

  /// The first of `steps` that `reviewer` may not have, by its place among them, nil where it may have each.
  private func firstNotIts(_ steps: [[String]], for reviewer: Reviewer) throws -> (
    index: Int, step: StepNotGiven
  )? {
    guard !reviewer.writers.mayHaveAll else { return nil }
    let written = try attributed(steps.flatMap(\.self), in: clone)
    var place = 0
    for (index, step) in steps.enumerated() {
      let commits = Array(written[place..<place + step.count])
      place += step.count
      if let why = reviewer.whyNotIts(commits) {
        return (index, StepNotGiven(commits: commits, why: why))
      }
    }
    return nil
  }

  /// How many commits the next range holds at the most, whoever has it, where `bound` is that reviewer's own number: no more
  /// than half of each range with which a reviewer came to its bound and whose last commit is not reviewed since, and why,
  /// where that is less. It is the same for the one that came to it and for another, which would spend as long on the same
  /// range to come to the bound with it too.
  func mostCommits(atMost bound: Int) throws -> (count: Int, why: String?) {
    var (most, why): (Int, String?) = (bound, nil)
    var ended: [(line: RangeLine, minutes: Int)] = []
    for line in lines.compactMap({ RangeLine($0) }) {
      guard case .atTheBound(_, let minutes) = line.end,
        !ended.contains(where: { line.range.isTheSame(as: $0.line.range) })
      else { continue }
      ended.append((line, minutes))
    }
    guard !ended.isEmpty else { return (bound, nil) }
    // asked once for all, so that a range that was reviewed since costs no git at each look
    let waiting = try waiting(upTo: last)
    for (line, minutes) in ended where waiting.contains(where: { $0.hasPrefix(line.tip) }) {
      guard let held = try commits(of: line.range, reachedBy: last, called: branch, in: clone)
      else { continue }
      let half = max(1, held.count / 2)
      guard half < most else { continue }
      most = half
      why =
        "a range of \(held.count) commits up to \(line.tip.prefix(12)) came to its bound of \(minutes) minutes with "
        + "\(line.reviewer), so until that commit is reviewed each range holds \(half) at the most, whoever reviews it"
    }
    return (most, why)
  }

  /// The ranges that the next one begins right after, though nobody read them whole at any time.
  var passedOver: [RangePassedOver] {
    let finished = Set(
      lines.compactMap { RangeLine($0) }.compactMap { line in
        if case .points = line.end, line.part == nil { line.tip } else { nil }
      })
    return counted.passedOver.filter {
      excluded.contains($0.range.tip) && !finished.contains($0.range.tip)
    }
  }

  /// The range of `commits` up to `tip` as `reviewer` has it, nil where they are none. `all` wait.
  private func range(upTo tip: String, of commits: [String], for reviewer: String, where all: Int)
    throws -> ReviewRange?
  {
    guard let first = commits.first else { return nil }
    // the newest failed line of R2 on this tip of each reviewer, as its lines stand in their order of time, whatever line of
    // a spent quota stands after it; one finished would have ended the range above. A line at the bound is waited after by
    // the same range alone: the last of the smaller ones ends at that tip too, and is no second try
    let range = NamedRange(excluded: excluded, tip: tip)
    var failedAt: [String: Date] = [:]
    for line in lines.compactMap({ RangeLine($0) }) where tip.hasPrefix(line.tip) {
      switch line.end {
      case .failed(let at?, _): failedAt[line.reviewer] = rangeLineTime(at)
      case .atTheBound(let at, _) where line.range.isTheSame(as: range):
        failedAt[line.reviewer] = rangeLineTime(at)
      case .failed(nil, _), .atTheBound, .points, .quotaSpent, .start: continue
      }
    }
    let firstCommitted = try timeCommitted(first, in: clone)
    let due = rangeDue(
      firstCommitted: firstCommitted, tipCommitted: try timeCommitted(tip, in: clone),
      failedOnTipAt: failedAt[reviewer], anotherFailedOnTipAt: failedAt.values.min(),
      isFull: all > commits.count)
    return ReviewRange(
      branch: branch, tip: tip, excluded: excluded, commits: commits, due: due,
      failedOnTip: failedAt, behind: CommitsBehind(commits: all, since: firstCommitted))
  }

  /// What follows where `range` comes to its bound now, by the lines that stand before that.
  func whatFollowsTheBound(of range: NamedRange) throws -> WhatFollowsTheBound {
    if try canBeCut(range, of: branch, endingAt: last, in: clone) { return .smallerRanges }
    return ends(atTheBoundOf: range, in: lines).count + 1 >= triesAtTheBound
      ? .nobody : .theSameRange
  }

  /// `rangeNamed`.
  func named(_ named: NamedRange, for reviewer: String) throws -> RangeNamed {
    let found = try stillWaiting(named, for: reviewer)
    guard case .toBeMade(let range) = found else { return found }
    let (most, why) = try mostCommits(atMost: .max)
    if let why, range.commits.count > most,
      try canBeCut(range.named, of: branch, endingAt: last, in: clone)
    {
      return .noLonger(why: "it holds \(range.commits.count) commits, and \(why)")
    }
    return found
  }

  /// `rangeNamed`, whatever number of commits a range is to hold now. Of a range whose review `isMade` it is enough that the
  /// ranges begin after no commit of those before it or a later one: a shorter range that ended meanwhile, as a branch's
  /// that landed, leaves the rest of its commits waiting, and its own line counts all the same.
  func stillWaiting(
    _ named: NamedRange, for reviewer: String, whoseReviewIsMade isMade: Bool = false
  )
    throws -> RangeNamed
  {
    let short = named.tip.prefix(12)
    let asked = "whether \(short), the last commit of the range, is a commit"
    guard let tip = try commitNamed(named.tip, whichTells: asked, in: clone),
      try isReached(tip, by: last, called: branch, in: clone)
    else { return .noLonger(why: "\(branch) does not hold its last commit, \(short)") }
    let commits = try waiting(upTo: tip)
    /// Of a last commit that counts: that it is reviewed, and by which finished line, nil where no finished review read it.
    func read() throws -> String? {
      guard commits.isEmpty, let by = try reviewThatRead(tip) else { return nil }
      return "its last commit, \(short), is reviewed: \(by)"
    }
    guard try Set(excluded) == Set(named.excluded) || isMade && counts(named.excluded) else {
      if let read = try read() { return .noLonger(why: read) }
      let after = excluded.map { String($0.prefix(12)) }.joined(separator: ", ")
      return .noLonger(
        why: excluded.isEmpty
          ? "no line of a reviewer says where the ranges begin"
          : "the ranges begin after \(after) now")
    }
    let all = try waiting(upTo: last).count
    let range = try range(upTo: tip, of: commits, for: reviewer, where: all)
    guard let range else {
      return .noLonger(why: try read() ?? "its last commit, \(short), is reviewed")
    }
    return .toBeMade(range)
  }

  /// The range of a finished review that holds `commit`, one that counts (`waiting`): nil where no finished line's range
  /// holds it, as of one before the first line, or of a range that nobody is given any more.
  private func finishedRange(holding commit: String) throws -> NamedRange? {
    let finished = rangesFinished(lines: lines, for: system, passedOver: [])
    guard !finished.isEmpty else { return nil }
    // a range holds the commit whose last is it or comes from it, and that begins after no such commit: one question
    // of git, however many the lines
    let fromIt =
      [commit]
      + (try answer(git(["rev-list", "--ancestry-path", "\(commit)..\(last)"]), in: clone)
        .split(separator: "\n").map(String.init))
    func isFromIt(_ given: String) -> Bool { fromIt.contains { $0.hasPrefix(given) } }
    return finished.first { isFromIt($0.tip) && !$0.excluded.contains(where: isFromIt) }
  }

  /// The finished review that read `commit`, one that counts, as a sentence says it, of a range in parts with the points of them
  /// all and the time of the last: nil where none did.
  func reviewThatRead(_ commit: String) throws -> String? {
    guard let range = try finishedRange(holding: commit) else { return nil }
    let noted = lines.compactMap { line in RangeLine(line).map { (line: line, read: $0) } }
    let read = noted.map(\.read)
    for (index, one) in read.enumerated() where one.range.isTheSame(as: range) {
      guard let its = linesThatFinishARange(with: index, of: read), let last = its.last else {
        continue
      }
      let points = its.reduce(0) { sum, at in
        if case .points(let count) = read[at].end { sum + count } else { sum }
      }
      return
        "\(one.reviewer) reviewed it, in the range \(range.words) of its notes, with \(points) point\(points == 1 ? "" : "s")"
        + (try notedAt(noted[last].line, in: clone))
    }
    return nil
  }

  /// The range of a finished review that read `given`, a commit of the default branch that counts, nil for any other.
  func rangeThatRead(_ given: String) throws -> NamedRange? {
    let asked = "whether \(given.prefix(12)), the last commit of a range that failed, is a commit"
    guard let commit = try commitNamed(given, whichTells: asked, in: clone),
      try isReached(commit, by: last, called: branch, in: clone), try waiting(upTo: commit).isEmpty
    else { return nil }
    return try finishedRange(holding: commit)
  }

  /// Whether each of `commits` is one that the ranges begin after, or that one of those reaches.
  private func counts(_ commits: [String]) throws -> Bool {
    try commits.allSatisfy { given in
      let asked = "whether \(given.prefix(12)), which a range begins after, is a commit"
      guard let commit = try commitNamed(given, whichTells: asked, in: clone) else { return false }
      return try excluded.contains {
        try isReached(commit, by: $0, called: String($0.prefix(12)), in: clone)
      }
    }
  }

  /// `rangeToReview`, and what is to be said of how it was cut for that reviewer.
  ///
  /// It ends before the first commit of the branch's own line that the reviewer may not have by the machine's file, or that merges
  /// such a one: what stands before that is its to review, and what comes after waits for the one that may have it, and then
  /// for this one again.
  func next(for reviewer: Reviewer) throws -> (found: RangeFound, said: [String]) {
    guard !excluded.isEmpty else { return (.start(tip: last), []) }
    var tip = last
    var said: [String] = []
    let (bound, whyFewer) = try mostCommits(atMost: reviewer.rangeCommits)
    var commits = try waiting(upTo: tip)
    let all = commits.count
    if all > bound || !reviewer.writers.mayHaveAll {
      let steps = try steps()
      let notIts = try firstNotIts(steps, for: reviewer)
      if let notIts, notIts.index == 0 {
        let since = try timeCommitted(commits[0], in: clone)
        return (.notIts(notIts.step, behind: CommitsBehind(commits: all, since: since)), said)
      }
      var count = 0
      // the first of the line is taken however many commits it merges, as none before it is left to end at
      for (index, step) in steps[..<(notIts?.index ?? steps.count)].enumerated() {
        guard index == 0 || count + step.count <= bound, let end = step.last else { break }
        (tip, count) = (end, count + step.count)
      }
      if all > bound || tip != last {
        commits = try waiting(upTo: tip)
        let ends =
          "\(all) commits wait, so the range ends at \(tip.prefix(12)), \(count) of them, and "
        if let notIts, steps[notIts.index - 1].last == tip {
          said.append(
            "\(ends)what follows is not \(reviewer.name)'s to review, as \(notIts.step.why.said)")
        } else {
          if let whyFewer { said.append(whyFewer) }
          said.append("\(ends)the rest are the next range")
        }
      }
    }
    guard let range = try range(upTo: tip, of: commits, for: reviewer.name, where: all) else {
      return (
        passedOver.contains { $0.range.tip == tip } ? .passedOver(tip: tip) : .reviewed(tip: tip),
        said
      )
    }
    return (.range(range), said)
  }

  /// What is to be said of where the ranges begin, whoever has the next one.
  var saidOfTheBeginning: [String] {
    counted.said
      + passedOver.map { one in
        let findings = one.reviewers.map {
          nameOfAFailedRange(tip: one.range.tip, reviewer: $0, system: system)
        }
        return
          "the range \(one.range.words) came to its bound \(triesAtTheBound) times, so the ranges begin after it, and it is "
          + "reviewed by nobody: the finding \(findings.joined(separator: " or ")) names its commits"
      }
  }
}

/// `, noted at <time>` of a line of origin's notes, fetched into `clone`, by the time of the commit of the notes that
/// brought it, as a finished line holds none: empty where git does not tell it.
func notedAt(_ line: String, in clone: String) throws -> String {
  let ref = "\(reviewNotesFetched)\(line.prefix { $0 != " " })"
  // the whole line, as a longer one may hold it
  let whole = "^" + line.replacing(/[\\.\[(*+?{|^$)]/) { "\\\($0.output)" } + "$"
  let (end, times, _) = try attempt(
    git(["log", "--format=%ct", "--pickaxe-regex", "-S\(whole)", ref]), in: clone)
  // the oldest, as a later commit of the notes may move it
  guard end == .exited(0), let first = times.split(separator: "\n").last,
    let seconds = TimeInterval(first)
  else { return "" }
  return ", noted at \(reviewTimeFormat().string(from: Date(timeIntervalSince1970: seconds)))"
}

/// The range `named` of `clone`, by the notes fetched into `reviewNotesFetched`, where it is still to be reviewed: the ranges
/// begin after exactly those commits, by the lines of every reviewer, and the default branch, which may have moved on past it,
/// holds its last commit, which nobody has reviewed. Else why it is to be made no longer. Nor is it where it holds more
/// commits than a range does since one came to its bound, whoever had that (`WhereRangesBegin.mostCommits`), and can be cut:
/// the smaller one is due in its place. How many commits it holds is not asked else: it was cut by the machine that names it.
func rangeNamed(
  _ named: NamedRange, in clone: String, by reviewer: String, for system: GateSystem = .linux
) throws -> RangeNamed {
  try WhereRangesBegin(in: clone, for: system).named(named, for: reviewer)
}

/// Why nothing that came of a review of the range `named` is to be written any more, by the notes fetched into
/// `reviewNotesFetched`: another machine noted that review, whichever reviewer it had make it, a failed one too, since
/// `before` were all the lines, or its last commit waits no longer, or not all before it counts any more. nil where neither
/// is so. Where the ranges begin by now, as after a shorter one that ended meanwhile, and how many commits one is to hold is not
/// asked, as the review is made.
func whyNoLongerWritten(
  _ named: NamedRange, in clone: String, by reviewer: String, since before: Set<String>,
  for system: GateSystem = .linux
) throws -> String? {
  let begin = try WhereRangesBegin(in: clone, for: system)
  if case .noLonger(let why) = try begin.stillWaiting(
    named, for: reviewer, whoseReviewIsMade: true)
  {
    return why
  }
  let new = begin.lines.first { line in
    guard !before.contains(line), let read = RangeLine(line) else { return false }
    return read.range.isTheSame(as: named)
  }
  return new.map { "another machine noted it meanwhile: \($0)" }
}

/// The range of origin's default branch in `clone` that nobody has reviewed, from the notes fetched into
/// `reviewNotesFetched` (the caller fetches origin and its notes first), as `reviewer` has it, and what was passed over, each
/// said as a line. It holds the reviewer's own number of commits at the most (`Reviewer.rangeCommits`), and fewer after a
/// range with which any reviewer came to its bound (`mostCommits`), or where the reviewer may not have what follows.
func rangeToReview(in clone: String, by reviewer: Reviewer, for system: GateSystem = .linux) throws
  -> (found: RangeFound, said: [String])
{
  let begin = try WhereRangesBegin(in: clone, for: system)
  let (found, said) = try begin.next(for: reviewer)
  return (found, begin.saidOfTheBeginning + said)
}

/// How the reviewer's copy of a range was made (`copyOfARange`).
enum RangeCopyForm: Equatable {
  /// A shallow clone of the range's history, cut at A, with no remote.
  case history
  /// A repository of one commit of the tip's tree without the paths left out, and beside it the differences and a
  /// file for each commit, made so as `why` says.
  case lastTree(why: String)
}

/// The reviewer's copy of `range` of `clone`: in `copy`, a folder not yet there, and in `beside`, made only for the
/// last tree's form. Neither holds a file of a path `leftOutOfAReview` names, nor an object of a commit before A.
///
/// The history's form is taken where the range is a line of commits on from one A, each of one parent, and no tree of A
/// or of the range holds a path left out: it is fetched over `file://`, as a clone of a local path takes every object
/// and may link them, to the depth of the range and A, by the commit's hash, and gets no remote. Else the copy is the
/// tip's tree without those paths, each file as committed (`withCommittedBytes`), committed alone, and `beside` holds `whole-from-<A12>.diff` for each A and
/// `commits/<n>-<short>.patch` for each commit, the oldest first, each without those paths, as a commit that adds and
/// removes a secret's file carries it in its patch.
func copyOfARange(_ range: ReviewRange, of clone: String, into copy: String, beside: String)
  throws -> RangeCopyForm
{
  let why = try whyNoHistory(of: range, in: clone)
  let plain = noConfigOfTheUser
  guard let why else {
    try FileManager.default.createDirectory(atPath: copy, withIntermediateDirectories: true)
    _ = try answer(
      gitThatMakesARepository(
        .initialized,
        ["--initial-branch=main", "--object-format=\(try kindOfIds(in: clone))", copy]),
      environment: .ofThisProcess(adding: plain))
    // the clone's own git, whose words these are and which git fetch gives none of its variables of a repository: by the
    // clone's info/grafts it would give a commit's other parent too, with files that no look at the range has seen
    let pack =
      "env \(variablesOfEachGit.map { "\($0)=\($1)" }.joined(separator: " ")) git "
      + "-c uploadpack.allowAnySHA1InWant=true upload-pack"
    _ = try answer(
      git([
        "-C", copy, "fetch", "--quiet", "--no-tags", "--depth=\(range.commits.count + 1)",
        "--upload-pack=\(pack)", URL(fileURLWithPath: clone).absoluteString, range.tip,
      ]), stoppingAfter: networkBound)
    _ = try answer(
      git(["-C", copy, "reset", "--quiet", "--hard", range.tip]),
      environment: .ofThisProcess(adding: plain))
    try FileManager.default.removeItem(atPath: "\(copy)/.git/FETCH_HEAD")
    return .history
  }
  try commitTheTree(of: range.tip, in: clone, into: copy)
  let leftOut = ["--", "."] + leftOutPathspecs(excluding: true)
  try FileManager.default.createDirectory(atPath: beside, withIntermediateDirectories: true)
  try withCommittedBytes(of: clone) { repository, environment in
    for excluded in range.excluded {
      // by git itself, as a text of this program's would hold no byte that is no UTF-8
      try write(
        whatIsPrintedBy: git(["diff", "--no-color", excluded, range.tip] + leftOut),
        to: "\(beside)/whole-from-\(excluded.prefix(12)).diff", in: repository,
        environment: .ofThisProcess(adding: environment))
    }
  }
  try writePatches(of: range.commits, in: clone, into: "\(beside)/commits", words: leftOut)
  return .lastTree(why: why)
}

/// `copy`, a folder not yet there, made a repository of one commit of the tree of `commit`, without the paths left out of a
/// review, and with no remote.
func commitTheTree(of commit: String, in clone: String, into copy: String) throws {
  try FileManager.default.createDirectory(atPath: copy, withIntermediateDirectories: true)
  let own = [
    "-c", "user.name=one-gate", "-c", "user.email=one-gate@localhost", "-c", "commit.gpgSign=false",
  ]
  let plain = ProgramEnvironment.ofThisProcess(adding: noConfigOfTheUser)
  _ = try answer(
    gitThatMakesARepository(.initialized, ["--initial-branch=main", copy]), environment: plain)
  try writeTreeForReview(of: commit, in: clone, into: copy)
  _ = try answer(git(["-C", copy, "add", "--all", "--force"]), environment: plain)
  _ = try answer(
    git(
      ["-C", copy] + own
        + ["commit", "--quiet", "--allow-empty", "--message", "The tree of \(commit)"]),
    environment: plain)
}

/// Each of `commits`, in their order, written as `<n>-<commit>.patch` into `folder`, made here, with its message and its
/// changes, those of the paths that `words`, git's from the -- on, name. By git itself, as a text of this program's would
/// hold no byte that is no UTF-8.
func writePatches(
  of commits: [String], in clone: String, into folder: String, ofPathsAsWritten: Bool = false,
  words: [String]
) throws {
  try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
  try withCommittedBytes(of: clone) { repository, environment in
    for (index, commit) in commits.enumerated() {
      let number = String(index + 1)
      let name =
        String(repeating: "0", count: max(0, 4 - number.count)) + number
        + "-\(commit.prefix(12)).patch"
      try write(
        whatIsPrintedBy: git(
          (ofPathsAsWritten ? ["--literal-pathspecs"] : []) + [
            "show", "--no-color", "--format=fuller", "--patch", "--diff-merges=first-parent",
            commit,
          ] + words), to: "\(folder)/\(name)", in: repository,
        environment: .ofThisProcess(adding: environment))
    }
  }
}

/// Why the range's history cannot be its copy, nil where it can (`copyOfARange`).
private func whyNoHistory(of range: ReviewRange, in clone: String) throws -> String? {
  guard range.excluded.count == 1, let first = range.commits.first else {
    return
      "the range begins after \(range.excluded.count) commits, so it is no line of commits on from one"
  }
  var parentOf: [String: [String]] = [:]
  for line in try answer(
    git(["rev-list", "--parents", range.tip] + range.excluded.map { "^\($0)" }), in: clone
  ).split(separator: "\n") {
    let words = line.split(separator: " ").map(String.init)
    parentOf[words[0]] = Array(words.dropFirst())
  }
  if let merge = range.commits.first(where: { parentOf[$0]?.count != 1 }) {
    return "its commit \(merge.prefix(12)) has \(parentOf[merge]?.count ?? 0) parents"
  }
  guard parentOf[first] == range.excluded else {
    return "its first commit \(first.prefix(12)) is no child of \(range.excluded[0].prefix(12))"
  }
  // a tree's paths as a difference from the empty tree, as ls-tree takes no glob
  let empty = try answer(git(["hash-object", "-t", "tree", "/dev/null"]), in: clone)
  for commit in range.excluded + range.commits {
    let held = try answer(
      git(
        ["diff", "--no-color", "--no-renames", "--name-only", "-z", empty, commit, "--"]
          + leftOutPathspecs(excluding: false)), in: clone)
    if let path = held.split(separator: "\0").first {
      return "the tree of \(commit.prefix(12)) holds \(path), a path left out of a review"
    }
  }
  return nil
}
