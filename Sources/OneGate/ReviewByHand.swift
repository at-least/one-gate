import Foundation

/// The reviewers that `one-gate review range` and `one-gate review plan` may have make the review: the machine's file's, in
/// their order, or the one alone that `--reviewer <name>` names.
struct ReviewersAsked {
  /// Each that the machine's file gives.
  let all: [Reviewer]
  /// Whether `--reviewer` names the one.
  let isOfOneName: Bool
  private(set) var inOrder: [Reviewer]

  init(_ name: String?, of machine: ReviewMachineFile) throws {
    all = try machine.reviewersWithinTheMemory()
    isOfOneName = name != nil
    guard let name else {
      inOrder = all
      return
    }
    inOrder = all.filter { $0.name == name }
    guard !inOrder.isEmpty else { throw Self.unknown(name, among: all, of: machine) }
  }

  /// Those of them alone that `can` have what is asked for.
  func only(whereEach can: (Reviewer) -> Bool) -> ReviewersAsked {
    var some = self
    some.inOrder.removeAll { !can($0) }
    return some
  }

  /// Those of them that a part of a path is said to be due to: one that stands by reads none unless it is named, as `--reviewer`
  /// names it (`partDueLongest`).
  var ofParts: ReviewersAsked { isOfOneName ? self : only { !$0.standsBy } }

  /// Why what is `system`'s to review is made by none of them, where none has a review made there, whichever other entry of
  /// the file has.
  func whyNoneOfThemReviews(on system: GateSystem) -> String {
    "none of the reviewers asked, \(inOrder.map(\.name).joined(separator: ", ")), has a review made on \(system.rawValue): "
      + "\"\(Reviewer.systemWord)\" in the \"given-to\" of one in \(reviewFileInHome) has its command make it there, and else "
      + "it is made on a machine that runs \(system.rawValue)"
  }

  /// The refusal of a name that the file of `machine` does not give, but those of `all`.
  static func unknown(_ name: String, among all: [Reviewer], of machine: ReviewMachineFile)
    -> Refused
  {
    Refused(
      "\(machine.path) gives no reviewer \(name), but \(all.map(\.name).joined(separator: ", ")): name one of those, or "
        + "give it there")
  }
}

/// One review had by the first of the reviewers that can: `work` has it made by one, and nil is that nothing is left of it. A
/// spent quota and a failure go on to the next, which is said, and so does an end that a command gave and origin has none of, but
/// not a review whose end is not known, as it may stand by now or go on. Given are the names of those that failed, each said, and none where one made it.
private func byTheFirstThatCan(
  _ asked: ReviewersAsked, _ what: String, say: (Line) -> Void,
  _ work: (_ reviewer: Reviewer, _ reaches: (StageOfATurn) -> Void) throws -> TurnHad?
) throws -> [String] {
  var failed: [String] = []
  for (index, reviewer) in asked.inOrder.enumerated() {
    let name = reviewer.name
    var stage = StageOfATurn.beforeTheReviewer
    let end: EndOfATurn
    do {
      guard let had = try work(reviewer, { stage = $0 }) else { return failed }
      if let why = had.failure { say(.failed("one-gate review: \(name): \(why)")) }
      end = had.end
    } catch {
      let status = interruptedStatus
      // a signal's own line is the last one, and says nothing of the points
      if status == nil || error is PointsNotTold {
        say(
          .failed(
            "one-gate review: \(name): \(saidOfAnEnd(by: error, in: "the review of \(what) by \(name)"))"
          ))
      }
      if let status { throw Refused("ended by a signal", end: .exited(status)) }
      end = stage.end(by: error)
    }
    let why: String
    switch end {
    case .done, .answered(.finished): return []
    case .failedOnceNoted: return [name]
    case .notNoted, .answered(.notNoted), .noEndCame: return failed + [name]
    case .quotaSpent, .answered(.quotaSpent): why = "\(name)'s quota is spent"
    case .failed, .notBegun, .nothingStarted, .falseEnd, .answered(.failed),
      .answered(.unfinishedAndNoted):
      failed.append(name)
      why = "\(name) did not make it"
    }
    try refuseIfInterrupted()
    if index + 1 < asked.inOrder.count {
      say(
        .passed("one-gate review: \(why), so \(what) goes on to \(asked.inOrder[index + 1].name)"))
    }
  }
  return failed
}

/// `one-gate review range [--reviewer <name>] [--system linux|macos]`, in a checkout: for each system that the repository's
/// gate runs on and one of the reviewers can review on, or for the one that is asked for, Linux before macOS, the range that
/// nobody has reviewed, reviewed now by the first of the reviewers that can, due or not, after the fetch of origin and its
/// notes. Where no line of any reviewer counts on the default branch a start line is noted on its tip and nothing is
/// reviewed, and where the tip is reviewed the next open part of a path that is read whole has its turn, due or not, by
/// those that may read one: a baseline's are its reviewer's alone. Nobody is asked who may not have what waits first by the
/// machine's file (`Reviewer.whyNotIts`). A failed review is noted, and a range's written as a finding, and a range's spent
/// quota is said alone (`reviewRange`). Given are the names of those that failed, each said, where none made it.
func reviewRangeOfACheckout(
  in folder: String, by asked: ReviewersAsked, for system: GateSystem?, shown: [String],
  findings: String, home: String, say: (Line) -> Void
) throws -> [String] {
  let root = try Repository(holding: folder).root
  try refuseWhatIsMissing(for: asked.inOrder, shown: shown, home: home)
  try fetchForReviews(root, say: say)
  let its = try systemsToReview(at: defaultBranch(of: root).tip, in: root)
  if let why = its.whyNotDivided {
    say(.passed("one-gate review: \(saidOfARangeNotDivided(why: why))"))
  }
  let systems = try its.asked(system, of: asked, in: root, say: say)
  try sayWhatIsToBeRead(
    in: root, by: asked.ofParts.inOrder, findings: findings, home: home, say: say)
  let begins = try its.systems.map { try WhereRangesBegin(in: root, for: $0) }
  if begins.contains(where: \.excluded.isEmpty), try aStartHidesNothing(of: begins) {
    try noteStart(
      at: begins[0].last, in: root,
      by: asked.inOrder.first { !$0.standsBy } ?? withoutThoseThatStandBy(asked.all)[0], say: say)
    return []
  }
  var failed: [String] = []
  for system in systems {
    if its.systems.count > 1 {
      say(.passed("one-gate review: the review on \(system.rawValue) of what waits in \(root)"))
    }
    failed += try reviewWhatWaits(
      in: root, for: system, readsParts: system == its.ofTheParts,
      by: asked.only { $0.canReview(on: system) }, shown: shown, findings: findings, home: home,
      say: say
    ).filter { !failed.contains($0) }
  }
  return failed
}

extension SystemsToReview {
  /// Why `--system` is refused that names `system`, which the gate does not run on: nil where it does. `gate` says whose gate
  /// that is, up to where what it runs on is told.
  func whyNotAsked(for system: GateSystem, of gate: String) -> String? {
    guard !systems.contains(system) else { return nil }
    return "\(onSystem) \(system.reviewName) asks for what the gate of \(gate): it runs on "
      + "\(systems.map(\.rawValue).joined(separator: " and ")) alone"
      + (whyNotDivided.map { ", as far as is known: \($0)" } ?? "")
  }

  /// Those of the repository's systems that a review by hand of `clone` is made for: `system`, or where none is named each
  /// that one of the reviewers asked can review on, where one that none can is said. Refused where none is left.
  func asked(
    _ system: GateSystem?, of reviewers: ReviewersAsked, in clone: String, say: (Line) -> Void
  ) throws -> [GateSystem] {
    if let system, let why = whyNotAsked(for: system, of: "\(clone) does not have") {
      throw Refused(why)
    }
    let wanted = system.map { [$0] } ?? systems
    let able = wanted.filter { one in reviewers.inOrder.contains { $0.canReview(on: one) } }
    guard !able.isEmpty else {
      throw Refused(
        "nothing is reviewed, as \(wanted.map(reviewers.whyNoneOfThemReviews).joined(separator: "; "))"
      )
    }
    for left in wanted where !able.contains(left) {
      say(
        .passed(
          "one-gate review: what is \(left.rawValue)'s to review is left as it is, as \(reviewers.whyNoneOfThemReviews(on: left))"
        ))
    }
    return able
  }
}

/// The range of `system` that waits in the checkout at `root`, or where none does and it `readsParts` the next open part of
/// a path, by the first of the reviewers that can, as `reviewRangeOfACheckout` says.
private func reviewWhatWaits(
  in root: String, for system: GateSystem, readsParts: Bool, by asked: ReviewersAsked,
  shown: [String], findings: String, home: String, say: (Line) -> Void
) throws -> [String] {
  let begin = try WhereRangesBegin(in: root, for: system)
  for line in begin.saidOfTheBeginning { say(.passed("one-gate review: \(line)")) }
  guard !begin.excluded.isEmpty else {
    say(
      .passed(
        "one-gate review: no line of a reviewer counts for \(system.rawValue), and a start is noted once what waits for the "
          + "other system is reviewed"))
    return []
  }
  let isARange = try !begin.waiting(upTo: begin.last).isEmpty
  // the part asked for where no range waits: one that stands by has one that is of no baseline of its own only where --reviewer
  // names it, and else a baseline of its own alone, as by its own accord
  let part = PartsAsked.anyNow(named: asked.isOfOneName)
  var asked = asked
  if isARange, !asked.all.allSatisfy(\.writers.mayHaveAll), let first = try begin.steps().first {
    asked = try asked.only(
      thoseThatMayReview: "what waits first in \(root)", attributed(first, in: root), on: system,
      instead: { "one-gate review range \(byAReviewer) \($0) \(onSystem) \(system.reviewName)" },
      say: say)
  }
  if !isARange {
    let isPassedOver = begin.passedOver.contains { $0.range.tip == begin.last }
    let by = isPassedOver ? nil : try begin.reviewThatRead(begin.last)
    say(
      .passed(
        "one-gate review: \(begin.last.prefix(12)), the default branch's tip, "
          + (isPassedOver
            ? "is not reviewed, and nothing waits up to it"
            : "is reviewed already\(by.map { ": \($0)" } ?? "")")))
    guard readsParts else { return [] }
    let reads = try pathsBeingRead(in: root).reads.filter { !$0.open.isEmpty }
    guard !reads.isEmpty else { return [] }
    let named = asked.inOrder.map(\.name).joined(separator: ", ")
    asked = asked.only { partDueLongest(reads, part, for: $0) != nil }
    guard !asked.inOrder.isEmpty else {
      say(
        .passed(
          "one-gate review: no part is read, as each that is open is of the baseline of "
            + "\(Set(reads.compactMap(\.onlyBy)).sorted().joined(separator: ", ")) alone, and asked was \(named)"
        ))
      return []
    }
  }
  /// The notes as they were fetched, until a reviewer has run.
  var asItStands: WhereRangesBegin? = begin
  return try byTheFirstThatCan(asked, isARange ? "the range" : "the part", say: say) {
    reviewer, reaches in
    if isARange {
      // the one before may have left an end at its bound, by which this one is given fewer commits
      let begin: WhereRangesBegin
      if let asItStands {
        begin = asItStands
      } else {
        try fetchForReviews(root, say: say)
        begin = try WhereRangesBegin(in: root, for: system)
      }
      asItStands = nil
      let said = try begin.next(for: reviewer).said
      for line in said { say(.passed("one-gate review: \(line)")) }
    }
    return try turnHad(
      isARange
        ? .range(.next(dueAt: nil), for: system, findings: findings, startsAReviewer: true)
        : .part(part, for: system, findings: findings),
      of: root, by: reviewer, among: asked.all, shown: shown, home: home, reaches: reaches, say: say
    )
  }
}

/// `one-gate review plan <commit> [--reviewer <name>]`, in a checkout of the repository: the plan the pushed commit adds or
/// changes, in a commit of documents alone, reviewed by the first of the reviewers that can. A review that finished is noted at
/// once on origin's `refs/notes/commit-review/<reviewer>` and its points told to the repository's session. What did not finish
/// is noted once that is so or no reviewer is left to ask, as the gate takes a spent quota for an answer where no other note
/// says otherwise, and would let the work through before the next reviewer has read the plan. One that needs a host which the
/// repository closes never reads it, so that is said and nobody waits for it; where nobody else is asked, it refuses as it
/// does of any review. Given are the names of those that failed, each said, where none made it.
func reviewPlan(
  _ given: String, in folder: String, by asked: ReviewersAsked, shown: [String], home: String,
  say: (Line) -> Void
) throws -> [String] {
  let root = try Repository(holding: folder).root
  let repository = try reviewedName(of: root)
  let fetched = try holdingTheRefsOfReviews(of: root, say: say) {
    try attemptInOneLog(
      gitThatWritesRefs(["fetch", "--quiet", "origin"]), in: root, stoppingAfter: networkBound)
  }
  guard fetched.end == .exited(0) else {
    throw Refused(
      "git fetch origin in \(root) ended with \(fetched.end.whatHappened): \(why(fetched.log)); a plan is reviewed as origin "
        + "holds it, so mend the fetch and run the command again")
  }
  let plan = try PlanToReview(given, in: root, of: repository)
  let written =
    asked.all.allSatisfy(\.writers.mayHaveAll) ? [] : try attributed([plan.commit], in: root)
  var asked = asked
  if !written.isEmpty {
    asked = try asked.only(
      thoseThatMayReview: "the plan of \(plan.commit.prefix(12))", written, on: nil,
      instead: { "one-gate review plan \(plan.commit) \(byAReviewer) \($0)" }, say: say)
  }
  let held = try reviewersWithAHostClosed(asked.all, in: root)
  let free = asked.only { held[$0.name] == nil }
  if !free.inOrder.isEmpty {
    asked = free
    for (_, why) in held.sorted(by: { $0.key < $1.key }) {
      say(.passed("one-gate review: \(why)"))
    }
  }
  try refuseWhatIsMissing(for: asked.inOrder, shown: shown, home: home)
  var answers: [(reviewer: Reviewer, answer: AnswerOnAPlan)] = []
  let failed = try byTheFirstThatCan(asked, "the plan", say: say) { reviewer, reaches in
    var stage = StageOfATurn.beforeTheReviewer
    do {
      let had = try turnHad(
        .plan(plan, .now), of: root, by: reviewer, among: asked.all, shown: shown, home: home,
        reaches: {
          stage = $0
          reaches($0)
        }, say: say)
      // one whose end did not come here may have answered or not
      if let had { answers.append((reviewer, had.end.answerOnAPlan ?? .notNoted)) }
      return had
    } catch {
      answers.append((reviewer, stage == .noted ? .finished : .notNoted))
      throw error
    }
  }
  let isFinished = answers.contains { $0.answer == .finished }
  var unasked: [String] = []
  if !isFinished {
    try fetchReviewNotes(repository: root, bound: networkBound, say: say)
    let lines = try reviewLines(of: plan.commit, repository: root)
    unasked = asked.all.filter { written.isEmpty || $0.whyNotIts(written, on: nil) == nil }.map(
      \.name
    )
    .filter {
      name in
      held[name] == nil && !answers.contains { $0.reviewer.name == name }
        && !lines.contains { isOfAPlan($0, by: name) }
    }
  }
  let ends = try noteWhatDidNotFinish(of: plan, answers, unasked: unasked, home: home, say: say)
  try sayWhatTheGateDoes(with: plan, by: asked.all, say: say)
  return isFinished ? failed : failed + ends.failed.filter { !failed.contains($0) }
}
