import Foundation

/// What a look at one clone found, by a thread of its own: values alone, which the thread that runs the command says and
/// keeps.
struct LookAtAClone: Sendable {
  /// nil where nothing of the clone is reviewed.
  var waiting: WhatWaits?
  /// What there is to say of the clone, each with no `one-gate review: ` before it.
  var said: [String] = []
  /// What the runs before kept of its repository, nil where the clone could not be looked at.
  var kept: PausesOfARepository?
  /// What could not be looked at, and why.
  var failed: [Failure] = []

  struct Failure: Equatable, Sendable {
    let what: String
    let why: String
  }
}

/// After the fetch of origin and its notes, what waits in `clone` at `now` for `reviewers`, and a start noted where no line of
/// any reviewer counts. Any error is kept by what it is of, so that the rest is looked at. The first look of a run says how many
/// points nobody weighed name a path that is read whole, which asks for the findings; the range that ends an entry says it
/// of that path itself. A reviewer that needs a host which the repository closes, by the lists as they are at this look, has no
/// part in what is reckoned, which is said: only the others do. Where there is no other, what would be due for it now is a failure
/// of the look, and nothing waits for it but a range that asks nobody anything.
func look(
  at clone: String, for reviewers: [Reviewer], of machine: ReviewMachineFile, home: String,
  now: Date, isTheFirst: Bool
) -> LookAtAClone {
  var found = LookAtAClone()
  func tried(_ what: String, _ work: () throws -> [String]) {
    do { found.said += try work() } catch {
      found.failed.append(LookAtAClone.Failure(what: what, why: "\(error)"))
    }
  }
  var fetched: String?
  tried(clone) {
    if let why = try whyNothingIsReviewed(
      of: clone, findings: machine.findings, machineFile: machine.path)
    {
      return [why]
    }
    // refused here, so that a clone whose name no review can be filed by is never the one chosen
    let name = try reviewedName(of: clone)
    var said: [String] = []
    try fetchForReviews(clone) { said.append($0.ofTheReviews) }
    // where it cannot be read nothing of the repository begins
    found.kept = try PausesOfARepository(of: name, home: home)
    fetched = name
    return said
  }
  guard let repository = fetched else {
    // of a clone that is passed over nothing waits
    guard !found.failed.isEmpty else { return found }
    found.waiting = WhatWaits(
      clone: clone, repository: nameOfClone(clone), isKnown: false)
    return found
  }
  var one = WhatWaits(clone: clone, repository: repository)
  // where the list is not read nobody is held, and that is told after what waits, which is known all the same
  let held = Result { try reviewersWithAHostClosed(reviewers, in: clone) }
  let namesHeld = Set(((try? held.get()) ?? [:]).keys)
  let isEachHeld = reviewers.allSatisfy { namesHeld.contains($0.name) }
  let reviewers = isEachHeld ? reviewers : reviewers.filter { !namesHeld.contains($0.name) }
  tried(clone) {
    one.plans = try plansToReview(in: clone, by: reviewers.map(\.name)).map {
      PlanThatWaits(commit: $0.commit, by: $0.by)
    }
    return []
  }
  tried(clone) {
    let (ranges, behind, said) = try rangesThatWait(in: clone, for: reviewers, at: now)
    (one.ranges, one.behind) = (ranges, behind)
    return said
  }
  var read: [(path: String, commit: String)] = []
  tried(clone) {
    let (reads, _, said) = try pathsBeingRead(in: clone)
    one.openParts = reads.map(\.open.count).reduce(0, +)
    for read in reads {
      if let reviewer = read.onlyBy { one.openOfABaseline[reviewer] = read.open.count }
    }
    for reviewer in reviewers.map(\.name) {
      one.partsDue[reviewer] =
        partDueLongest(reads, .due(at: .distantFuture), for: reviewer)?.part.due(for: reviewer)
    }
    for path in reads
    where !path.open.isEmpty && path.onlyBy == nil
      && !read.contains(where: { $0.path == path.path })
    {
      read.append((path.path, path.commit))
    }
    return (said + saidOfTheParts(of: reads, for: reviewers.map(\.name))).map { "\(clone): \($0)" }
  }
  one.isKnown = found.failed.isEmpty
  tried(clone) {
    let held = try held.get()
    guard !held.isEmpty else { return [] }
    let why = held.sorted { $0.key < $1.key }.map(\.value).joined(separator: "\n")
    if isEachHeld {
      let before = one
      one = one.without(namesHeld)
      guard one.kindsDue(at: now) == before.kindsDue(at: now) else { throw Refused(why) }
    }
    return ["\(clone): \(why)"]
  }
  found.waiting = one
  if isTheFirst {
    tried(clone) {
      var said: [String] = []
      try sayPointsNotTakenUp(
        of: read, in: clone, findings: machine.findingsOrigin(), home: home
      ) { said.append($0.ofTheReviews) }
      return said
    }
  }
  return found
}

/// The range of a clone that waits as each reviewer would have it, how many commits do, and what is to be said of it, with when
/// it is due: none where the tip is reviewed, or ends a range that is given to nobody any more, or no line of any reviewer
/// counts there, where a start is then noted by the first of them.
private func rangesThatWait(in clone: String, for reviewers: [Reviewer], at now: Date) throws -> (
  [String: RangeThatWaits], behind: CommitsBehind?, said: [String]
) {
  let begin = try WhereRangesBegin(in: clone)
  var said = begin.saidOfTheBeginning.map { "\(clone): \($0)" }
  var ranges: [String: RangeThatWaits] = [:]
  var behind: CommitsBehind?
  // most reviewers have the same range
  var asksNobodyUpTo: [String: Bool] = [:]
  for reviewer in reviewers {
    let (found, told) = try begin.next(for: reviewer.name, commitsAtMost: reviewer.rangeCommits)
    switch found {
    case .start(let tip):
      try noteStart(at: tip, in: clone, by: reviewer) { said.append($0.ofTheReviews) }
      return ([:], nil, said)
    case .reviewed(let tip):
      return ([:], nil, said + ["\(clone): reviewed up to its tip, \(tip.prefix(12))"])
    case .passedOver(let tip):
      return (
        [:], nil,
        said + [
          "\(clone): nothing waits up to its tip, \(tip.prefix(12)), which is not reviewed"
        ]
      )
    case .range(let range):
      let begins = "\(clone) by \(reviewer.name): "
      said += told.map { begins + $0 }
      said.append(
        "\(begins)\(range.commits.count) commits up to \(range.tip.prefix(12)) wait, due at "
          + reviewTimeFormat().string(from: range.due))
      var startsNoReviewer = false
      if range.due <= now {
        startsNoReviewer = try asksNobodyUpTo[range.tip] ?? asksNobody(range, of: clone)
        asksNobodyUpTo[range.tip] = startsNoReviewer
      }
      ranges[reviewer.name] = RangeThatWaits(
        due: range.due, startsNoReviewer: startsNoReviewer,
        hasFailed: range.failedOnTip[reviewer.name] != nil)
      behind = range.behind
    }
  }
  return (ranges, behind, said)
}

/// What each line of `one-gate review` begins with.
let reviewLineBegins = "one-gate review: "

extension Line {
  /// The line's text without what the command's lines begin with, which who says it puts there.
  fileprivate var ofTheReviews: String {
    switch self {
    case .passed(let text), .failed(let text):
      text.hasPrefix(reviewLineBegins) ? String(text.dropFirst(reviewLineBegins.count)) : text
    }
  }
}

/// `say` for a review that runs beside others, whose lines come between one another: each names the reviewer and the
/// repository, each line of what a program printed too.
func naming(_ pair: ReviewerOfARepository, _ say: @escaping @Sendable (Line) -> Void)
  -> @Sendable (Line) -> Void
{
  @Sendable func of(_ text: String) -> String {
    text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
      "\(reviewLineBegins)\(pair.repository) by \(pair.reviewer): "
        + (line.hasPrefix(reviewLineBegins) ? line.dropFirst(reviewLineBegins.count) : line)
    }.joined(separator: "\n")
  }
  return { line in
    switch line {
    case .passed(let text): say(.passed(of(text)))
    case .failed(let text): say(.failed(of(text)))
    }
  }
}
