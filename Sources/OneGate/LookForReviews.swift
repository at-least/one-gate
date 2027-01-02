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
/// of the look, and nothing waits for it but a range that asks nobody anything. One that stands by is none of those others, as
/// it is given nothing that they may review.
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
  func isHeld(_ reviewer: Reviewer) -> Bool { namesHeld.contains(reviewer.name) }
  /// Whether the others of its kind have all that this one would, so that nothing waits for it.
  func isLeftOut(_ reviewer: Reviewer) -> Bool {
    isHeld(reviewer)
      && reviewers.contains {
        other in
        !isHeld(other) && other.standsBy == reviewer.standsBy
          && other.writers.neverReviewed.isEmpty
          && GateSystem.allCases.allSatisfy {
            !reviewer.canReview(on: $0) || other.canReview(on: $0)
          }
      }
  }
  let reviewers = reviewers.filter { !isLeftOut($0) }
  let isAnyHeld = reviewers.contains(where: isHeld)
  tried(clone) {
    let (plans, said) = try plansThatWait(in: clone, for: reviewers, of: machine)
    one.plans = plans
    return said
  }
  tried(clone) {
    let (ranges, behind, said) = try rangesThatWait(
      in: clone, for: reviewers, of: machine, at: now)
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
    let system = try systemOfTheParts(of: clone)
    one.systemOfTheParts = system
    let able = reviewers.filter { $0.canReview(on: system) }
    for reviewer in able {
      let next = partDueLongest(reads, .due(at: .distantFuture), for: reviewer)
      one.partsDue[reviewer.name] = next?.part.due(for: reviewer.name)
    }
    for path in reads
    where !path.open.isEmpty && path.onlyBy == nil
      && !read.contains(where: { $0.path == path.path })
    {
      read.append((path.path, path.commit))
    }
    var told = said + saidOfTheParts(of: reads, for: withoutThoseThatStandBy(able).map(\.name))
    if one.openParts > 0, !machine.reviewers.contains(where: { $0.canReview(on: system) }) {
      told.append(
        "the parts of its paths wait, as \(whyNoneReviews(on: system, by: machine.path))")
    }
    return
      told
      .map { "\(clone): \($0)" }
  }
  one.isKnown = found.failed.isEmpty
  tried(clone) {
    let held = try held.get()
    guard !held.isEmpty else { return [] }
    let why = held.sorted { $0.key < $1.key }.map(\.value).joined(separator: "\n")
    if isAnyHeld {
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

/// The plans of a clone that wait, each for those of `reviewers` that may have it, and what is to be said of one that no entry of
/// the file of `machine` may have, which waits for nobody.
private func plansThatWait(
  in clone: String, for reviewers: [Reviewer], of machine: ReviewMachineFile
) throws -> ([PlanThatWaits], said: [String]) {
  let plans = try plansToReview(in: clone, by: reviewers.map(\.name))
  guard !machine.reviewers.allSatisfy(\.writers.mayHaveAll) else {
    return (plans.map { PlanThatWaits(commit: $0.commit, by: $0.by) }, [])
  }
  var said: [String] = []
  let waiting = try zip(plans, attributed(plans.map(\.commit), in: clone)).compactMap { plan, its in
    if !machine.reviewers.contains(where: { $0.whyNotIts([its], on: nil) == nil }) {
      said.append(
        "\(clone): "
          + whyNobodyMayReview(
            "the plan of \(plan.commit.prefix(12))", among: machine.reviewers, [its], on: nil))
    }
    let by = plan.by.filter { name in
      reviewers.contains { $0.name == name && $0.whyNotIts([its], on: nil) == nil }
    }
    return by.isEmpty ? nil : PlanThatWaits(commit: plan.commit, by: by)
  }
  return (waiting, said)
}

/// Why what waits for a review on `system` is begun by nobody, where no entry of the machine's file at `path` can review
/// there, and what has it reviewed.
func whyNoneReviews(on system: GateSystem, by path: String) -> String {
  "no entry of \(path) has a review made on \(system.rawValue): add \"\(Reviewer.systemWord)\" to the \"given-to\" of one whose "
    + "command reaches a machine that runs \(system.rawValue), or review on such a machine"
}

/// The ranges of a clone that wait, of each system that its gate runs on, as each reviewer that can review there would have
/// them, how many commits do, each counted once though both systems wait for it, and what is to be said of them. Where no
/// line of any reviewer counts for a system a start, which is one for both, is noted by the first of `reviewers` that does
/// not stand by, once nothing waits for the other that it would hide.
private func rangesThatWait(
  in clone: String, for reviewers: [Reviewer], of machine: ReviewMachineFile, at now: Date
) throws -> ([RangeKey: RangeThatWaits], behind: CommitsBehind?, said: [String]) {
  let its = try systemsToReview(at: defaultBranch(of: clone).tip, in: clone)
  var said = its.whyNotDivided.map { ["\(clone): \(saidOfARangeNotDivided(why: $0))"] } ?? []
  let begins = try its.systems.map { try WhereRangesBegin(in: clone, for: $0) }
  let withNoLine = begins.filter(\.excluded.isEmpty)
  if let first = withNoLine.first,
    let noting = withoutThoseThatStandBy(reviewers).first ?? reviewers.first
  {
    guard try aStartHidesNothing(of: begins) else {
      said.append(
        "\(clone)\(first.system.saidBesideLinux): no line of a reviewer counts, and a start is noted once what waits for the "
          + "other system is reviewed")
      return try ranges(by: begins.filter { !$0.excluded.isEmpty }, said)
    }
    try noteStart(at: first.last, in: clone, by: noting) { said.append($0.ofTheReviews) }
    return ([:], nil, said)
  }
  return try ranges(by: begins, said)

  func ranges(by begins: [WhereRangesBegin], _ before: [String]) throws -> (
    [RangeKey: RangeThatWaits], behind: CommitsBehind?, said: [String]
  ) {
    var all: [RangeKey: RangeThatWaits] = [:]
    var (most, said): (CommitsBehind?, [String]) = (nil, before)
    for begin in begins {
      let (ranges, behind, told) = try rangesThatWait(
        by: begin, for: reviewers, of: machine, at: now)
      for (name, range) in ranges { all[RangeKey(reviewer: name, system: begin.system)] = range }
      said += told
      // both are of one history up to one tip, so the longer holds the other
      if let behind, behind.commits > (most?.commits ?? 0) { most = behind }
    }
    return (all, most, said)
  }
}

/// The range of a clone that waits for the system of `begin` as each reviewer that can review there would have it, how many
/// commits do, and what is to be said of it, with when it is due: none where the tip is reviewed, or ends a range that is
/// given to nobody any more. Where no entry of the file of `machine` that can review there may have what waits first, that
/// is said as what holds the ranges up.
///
/// Where none of `reviewers` can review there, that is said and the range waits, but for one that asks nobody anything, which
/// any of them notes.
private func rangesThatWait(
  by begin: WhereRangesBegin, for reviewers: [Reviewer], of machine: ReviewMachineFile,
  at now: Date
) throws -> ([String: RangeThatWaits], behind: CommitsBehind?, said: [String]) {
  let system = begin.system
  let clone = begin.clone + system.saidBesideLinux
  var said = begin.saidOfTheBeginning.map { "\(clone): \($0)" }
  var ranges: [String: RangeThatWaits] = [:]
  var behind: CommitsBehind?
  // most reviewers have the same range
  var asksNobodyUpTo: [String: Bool] = [:]
  let able = reviewers.filter { $0.canReview(on: system) }
  let noting = withoutThoseThatStandBy(reviewers).first ?? reviewers.first
  for reviewer in able.isEmpty ? [noting].compactMap(\.self) : able {
    let (found, told) = try begin.next(for: reviewer)
    switch found {
    // told of every system at once, before this
    case .start: return ([:], nil, said)
    case .reviewed(let tip):
      return ([:], nil, said + ["\(clone): reviewed up to its tip, \(tip.prefix(12))"])
    case .passedOver(let tip):
      return (
        [:], nil,
        said + [
          "\(clone): nothing waits up to its tip, \(tip.prefix(12)), which is not reviewed"
        ]
      )
    case .notIts(_, let commits) where able.isEmpty:
      return (
        [:], commits,
        said + [
          "\(clone): \(commits.commits) commits wait, as \(whyNoneReviews(on: system, by: machine.path))"
        ]
      )
    case .notIts(let step, let commits):
      behind = commits
      if !machine.reviewers.contains(where: {
        $0.canReview(on: system) && $0.whyNotIts(step.commits, on: system) == nil
      }) {
        let first = step.firstNotGiven.prefix(12)
        let nobody = whyNobodyMayReview(
          "what waits there first", among: machine.reviewers, step.commits, on: system)
        return (
          [:], behind,
          said + [
            "\(clone): \(commits.commits) commits wait, and its ranges are held up at \(first), as \(nobody)"
          ]
        )
      }
      said.append(
        "\(clone) by \(reviewer.name): no range waits for it now, as what is first is not its to review: "
          + step.why.said)
    case .range(let range):
      if able.isEmpty, try !asksNobody(range, of: begin.clone, for: system) {
        return (
          [:], range.behind,
          said + [
            "\(clone): \(range.behind.commits) commits wait, as \(whyNoneReviews(on: system, by: machine.path))"
          ]
        )
      }
      let begins = "\(clone) by \(reviewer.name): "
      said += told.map { begins + $0 }
      said.append(
        "\(begins)\(range.commits.count) commits up to \(range.tip.prefix(12)) wait, due at "
          + reviewTimeFormat().string(from: range.due))
      var startsNoReviewer = false
      if range.due <= now {
        startsNoReviewer =
          try asksNobodyUpTo[range.tip]
          ?? asksNobody(range, of: begin.clone, for: system)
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
/// repository, each line of what a program printed too, and the system where it is not Linux's.
func naming(
  _ pair: ReviewerOfARepository, on system: GateSystem,
  _ say: @escaping @Sendable (Line) -> Void
) -> @Sendable (Line) -> Void {
  @Sendable func of(_ text: String) -> String {
    text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
      "\(reviewLineBegins)\(pair.repository)\(system.saidBesideLinux) by \(pair.reviewer): "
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
