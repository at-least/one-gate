import Foundation

/// What `branchNamed` found of the range of a branch.
enum BranchNamed: Equatable {
  /// `branches` are the names of those of origin that end at its last commit.
  case toBeMade(ReviewRange, branches: [String])
  /// A reviewer finished it, as that line of its notes says.
  case reviewed(line: String)
  case noLonger(why: String)
}

/// The line of `lines` by which a reviewer finished the very range `named` for `system`, whoever it was and on whatever it
/// stood then.
func lineOfAFinishedReview(
  of named: NamedRange, among lines: [String], for system: GateSystem = .linux
) -> String? {
  lines.first { line in
    guard let read = RangeLine(line), read.part == nil, read.applies(to: system),
      case .points = read.end
    else { return false }
    return read.range.isTheSame(as: named)
  }
}

/// The names of the branches of origin whose last commit is `commit`, as the last fetch into `clone` left them.
func branches(endingAt commit: String, in clone: String) throws -> [String] {
  let origin = "refs/remotes/origin/"
  return try answer(
    git(["for-each-ref", "--points-at", commit, "--format=%(refname)", origin]), in: clone
  ).split(separator: "\n").map { String($0.dropFirst(origin.count)) }.filter { $0 != "HEAD" }
}

/// The commits of `range`, the oldest first.
func commitsInOrder(of range: NamedRange, in clone: String) throws -> [String] {
  try answer(
    git(
      ["rev-list", "--reverse", "--topo-order", range.tip] + range.excluded.map { "^\($0)" }),
    in: clone
  ).split(separator: "\n").map(String.init)
}

/// The range `named` of a branch that is to be reviewed on `system` before it lands, by origin's branches and notes as they
/// were fetched into `clone`: it is to be made while a branch of origin ends at its last commit, the default branch does not
/// hold that, and the one it begins after is the commit from which the branch left the default one. A branch that was
/// rebased or got another commit since ends elsewhere, so that nothing is said of it by a review of what it was.
func branchNamed(_ named: NamedRange, in clone: String, for system: GateSystem = .linux) throws
  -> BranchNamed
{
  if let line = lineOfAFinishedReview(of: named, among: try linesNoted(in: clone), for: system) {
    return .reviewed(line: line)
  }
  let short = String(named.tip.prefix(12))
  let asked = "whether \(short), the last commit of the branch, is a commit"
  guard let tip = try commitNamed(named.tip, whichTells: asked, in: clone) else {
    return .noLonger(why: "no branch of origin holds its last commit, \(short)")
  }
  let (branch, last) = try defaultBranch(of: clone)
  guard try !isReached(tip, by: last, called: branch, in: clone) else {
    return .noLonger(
      why:
        "origin's default branch holds its last commit, \(short), whose commits are the daily reviews' to read"
    )
  }
  let branches = try branches(endingAt: tip, in: clone)
  guard !branches.isEmpty else {
    return .noLonger(
      why:
        "no branch of origin ends at \(short) any more, as after a rebase, a new commit or its deletion"
    )
  }
  let bases = try mergeBases(last, tip, in: clone)
  guard named.excluded.count == 1, bases.contains(named.excluded[0]) else {
    return .noLonger(
      why: "the branch left origin's default branch "
        + (bases.first.map { "at \($0.prefix(12))" } ?? "at no commit that both hold")
        + ", and not at \(named.excluded.map { String($0.prefix(12)) }.joined(separator: ", "))")
  }
  return .toBeMade(try theWhole(of: named, in: clone), branches: branches)
}

/// The range `named` of a branch as one to review: whole, and due at once.
func theWhole(of named: NamedRange, in clone: String) throws -> ReviewRange {
  let commits = try commitsInOrder(of: named, in: clone)
  let first = try timeCommitted(commits.first ?? named.tip, in: clone)
  return ReviewRange(
    branch: named.tip, tip: named.tip, excluded: named.excluded, commits: commits, due: first,
    failedOnTip: [:], behind: CommitsBehind(commits: commits.count, since: first))
}

/// The range by which origin's `branch` is reviewed, as the last fetch into `clone` left it: from the commit where it left the
/// default branch to its last.
func rangeOfTheBranch(_ branch: String, in clone: String) throws -> NamedRange {
  let ref = "refs/remotes/origin/\(branch)"
  // by the ref's own name, as git takes `x~2` and `x@{1}` for a commit too, and origin/HEAD is the default branch again
  let isThere =
    try branch != "HEAD"
    && answerWhereItPasses(git(["show-ref", "--verify", "--hash", ref]), in: clone) != nil
  guard isThere, let tip = try commitNamed(ref, whichTells: "the last commit of \(ref)", in: clone)
  else {
    throw Refused(
      "origin has no branch \(branch): give its name as git ls-remote --heads origin prints it after refs/heads/, once the "
        + "branch is pushed")
  }
  let (main, last) = try defaultBranch(of: clone)
  guard try !isReached(tip, by: last, called: main, in: clone) else {
    throw Refused(
      "origin's default branch holds the branch \(branch) already, up to its last commit \(tip.prefix(12)): what stands there "
        + "is read by the daily reviews")
  }
  guard let base = try mergeBases(last, tip, in: clone).first else {
    throw Refused(
      "the branch \(branch) has no commit in common with origin's default branch, so no commit is known from which it is to "
        + "be reviewed: begin it from the default branch")
  }
  return NamedRange(excluded: [base], tip: tip)
}

/// The newest commits that both `one` and `other` hold: more than one where each was merged into the other, none where the two
/// have no history together.
func mergeBases(_ one: String, _ other: String, in clone: String) throws -> [String] {
  let words = git(["merge-base", "--all", one, other])
  let (end, commits, errors) = try attempt(words, in: clone)
  // git ends with 1 where there is none
  if end == .exited(1), commits.isEmpty, errors.isEmpty { return [] }
  guard end == .exited(0) else {
    throw Refused(
      "\(OneGate.named(words)) in \(clone) ended with \(end.whatHappened): \(errors)\n\(try mendOfWhatIsLacking(in: clone))",
      end: end)
  }
  return commits.split(separator: "\n").map(String.init)
}

/// What the line of a review begins with that says what its reviewer said of its spent quota, which may name when that is
/// back: whoever had the review made by a command finds it by that among the lines of the command.
let saidOfASpentQuota = "one-gate review: what the reviewer said of its quota: "

/// The range `named` of a branch reviewed by one of the machine's reviewers before it lands, as `reviewRange` has one of the
/// default branch, and beside it: the two hold no lock together but that of the clone's refs. `task` is what the branch was
/// written for, which the reviewer finds beside its copy. nil, and said, where it is to be made no longer (`branchNamed`), once the
/// lock is held and again before anything of it is written, but that a branch which moved on meanwhile keeps what was read of it.
///
/// One that finished is noted on origin as any range is, on its last commit, and its points are findings that name the
/// branch: by its line its commits count as reviewed once the default branch holds that commit and all before it counts
/// (`CountedCommits`), and until then for nothing. Any other end is noted nowhere, as a daily range would be judged by it:
/// why it failed is said here alone. A start is noted first where none stands on the default branch
/// (`noteAStartWhereNoneStands`), by the first of `all`, the machine's file's reviewers, that does not stand by. The points
/// that a review had written by its `bound` are kept as findings, which hold no line to be noted. It is the review of
/// `system`, which judges that one's files as `rangeDivision` tells them, and starts no reviewer where the branch changes
/// none.
func reviewBranch(
  _ named: NamedRange, for system: GateSystem, of clone: String, by reviewer: Reviewer,
  as agent: Agent, task: Data,
  shown: [String], findings: String, home: String, among all: [Reviewer], bound: Int,
  reaches: (StageOfATurn) -> Void, say: (Line) -> Void
) throws -> TurnHad? {
  let began = ContinuousClock.now
  let repository = try reviewedName(of: clone)
  let again =
    NamedReview(
      reviewer: reviewer.name, kind: .branch(named), system: system == .linux ? nil : system
    ).command + " < <the task> in \(clone)"
  return try inTurn(
    .branch(commit: named.tip, reviewer: reviewer.name, system: system), of: repository, home: home,
    say: say
  ) {
    var stage = StageOfATurn.beforeTheReviewer
    func comes(to next: StageOfATurn) {
      stage = next
      reaches(next)
    }
    try fetchForReviews(clone, say: say)
    let (range, names): (ReviewRange, [String])
    switch try branchNamed(named, in: clone, for: system) {
    case .toBeMade(let found, let branches): (range, names) = (found, branches)
    case .reviewed(let line):
      say(
        .passed(
          "one-gate review: the range \(named.words) of a branch is reviewed already: \(line)\(try notedAt(line, in: clone))"
        ))
      return nil
    case .noLonger(let why):
      say(
        .passed(
          "one-gate review: the range \(named.words) of a branch is to be made no longer, as \(why)"
        ))
      return nil
    }
    // before a reviewer runs, so that a daily look meanwhile finds it and notes none that reaches the branch once it landed
    try noteAStartWhereNoneStands(in: clone, among: all, again: again, say: say)
    let its =
      "the range \(range.words) of the branch\(names.count == 1 ? "" : "es") \(names.joined(separator: " and ")) of \(repository)"
    let answer =
      "\(home)/\(reviewsFolderInHome)/\(repository)/"
      + nameOfARangesAnswer(endingAt: range.tip, by: reviewer.name)
    let notReviewed = try RangeNotReviewed(range, of: clone)
    let division = try rangeDivision(range, notReviewed: notReviewed.counting, in: clone)
    let notedSystem = division.notedSystem(for: system)
    /// What the review has to write, kept until origin has it: said as the run leaves it, where it did not get there.
    var kept: KeptReview?
    defer { kept?.saysWhereItStays(say: say) }
    /// The line of `end` and what is noted beside it, where it is noted: a count of points alone.
    func lines(of end: RangeReviewEnd) -> [String] {
      guard case .points = end,
        let line = rangeNoteLine(
          reviewer, excluded: range.excluded, tip: range.tip, end: end, for: notedSystem)
      else { return [] }
      guard division.ownsNotReviewedLines(for: system) else { return [line] }
      return [line] + notReviewed.lines(of: reviewer, reviewed: range.words)
    }
    /// Notes `end`, a count of points: nil where another machine noted that this very range is reviewed.
    func note(_ end: RangeReviewEnd) throws -> String? {
      let noted = lines(of: end)
      guard let line = noted.first else { return nil }
      let isNoted = try appendNote(
        noted, on: range.tip, of: reviewer, in: clone, again: again, sending: kept?.folder,
        answer: answer,
        unless: { lineOfAFinishedReview(of: named, among: [$0], for: system) != nil }, say: say)
      kept?.remove(say: say)
      guard isNoted else { return nil }
      comes(to: .noted)
      for other in noted.dropFirst() {
        say(.passed("one-gate review: noted beside its end: \(other)"))
      }
      return line
    }
    let written = try withFindings(at: findings, home: home, say: say) { findings in
      try findings.of(repository)
    }
    let stands = endsThatStand(
      of: repository, by: reviewer, among: written, lines: try linesNoted(in: clone), for: system,
      notedSystem: notedSystem
    ).first {
      if case .points = $0.end { $0.range.isTheSame(as: named) } else { false }
    }
    if let stands {
      say(
        .passed(
          "one-gate review: the findings of a review of \(its) stand with no note of it, as a run ended between its "
            + "pushes, so nothing of it is reviewed again"))
      comes(to: stage.asItWrites)
      guard let line = try note(stands.end) else { return nil }
      say(
        .passed(
          "one-gate review: noted on origin's \(reviewNotesOnOrigin)\(reviewer.name): \(line)"))
      return TurnHad(end: .done)
    }
    say(
      .passed(
        "one-gate review: \(its), \(range.commits.count) commit\(range.commits.count == 1 ? "" : "s"), by "
          + "\(reviewer.name) (\(reviewer.model))"))
    for line in notReviewed.said + division.said(for: system) {
      say(.passed("one-gate review: \(line)"))
    }
    if notReviewed.isNoneToReview || !division.hasFiles(for: system) {
      let why =
        notReviewed.isNoneToReview
        ? "each commit of the branch changes only paths that are not reviewed, \(OneGate.named(notReviewed.counting))"
        : "the branch changes no file that is \(system.rawValue)'s to review"
      comes(to: stage.asItWrites)
      guard let line = try note(.points(0)) else { return nil }
      say(
        .passed(
          "one-gate review: no reviewer was started, as \(why): noted on origin's \(reviewNotesOnOrigin)\(reviewer.name): "
            + "\(line) (\(seconds(since: began))s)"))
      return TurnHad(end: .done)
    }
    let closed = try closedHosts(of: clone, to: reviewer, beginsAfter: range.excluded, say: say)
    try removeWhatEndedReviewsLeft(home: home, say: say)
    /// Whether its points may be written: not once another machine finished this very range, which is said.
    func mayBeWritten() throws -> Bool {
      let line = try lookingAgain {
        try fetchForReviews(clone, say: say)
        return lineOfAFinishedReview(
          of: named, among: try linesNoted(in: clone), for: system)
      }
      if let line {
        say(
          .passed(
            "one-gate review: nothing of \(its) is written, as another machine noted it meanwhile: \(line)"
          ))
        kept?.remove(say: say)
        return false
      }
      comes(to: stage.asItWrites)
      return true
    }
    /// By the fetch of that look.
    func hasLanded() throws -> Bool {
      let (main, last) = try defaultBranch(of: clone)
      return try isReached(range.tip, by: last, called: main, in: clone)
    }
    let underReview = RangeUnderReview(
      range: range, clone: clone, repository: repository, reviewer: reviewer, agent: agent,
      notReviewed: notReviewed.counting, closed: closed, answer: answer, written: written,
      stands: .onBranches(names), task: task, system: system, notedSystem: notedSystem,
      filesToReview: division.filesToReview(for: system), whyNotDivided: division.whyNotDivided)
    let ended: RangeAnswered? = try withAReviewsFolder(home: home, say: say) { folder in
      let answered = try underReview.answered(
        shown: shown, home: home, folder: folder, bound: bound, reaches: { comes(to: $0) }, say: say
      )
      switch answered.end {
      case .quotaSpent, .failed: return answered
      case .points, .atTheBound:
        let raised = timestamp()
        kept = underReview.keep(
          answered, raised: raised, folder: folder, lines: lines(of: answered.end),
          isOnTheDefaultBranch: try hasLanded(), say: say)
        guard
          try underReview.writeFindings(
            of: answered, raised: raised, findings: findings, home: home, folder: folder,
            mend: kept?.howItIsSent ?? "run the same command again",
            where: mayBeWritten, isOnTheDefaultBranch: hasLanded, say: say)
        else { return nil }
        // of one with no line to note, origin has all of it now
        if kept?.lines.isEmpty == true { kept?.remove(say: say) }
        return answered
      }
    }
    guard let ended else { return nil }
    let after = "the answer is \(answer) (\(seconds(since: began))s)"
    let unsaid = "so \(its) is not reviewed, and nothing is noted; \(after)"
    switch ended.end {
    case .points:
      guard let line = try note(ended.end) else { return nil }
      say(
        .passed(
          "one-gate review: noted on origin's \(reviewNotesOnOrigin)\(reviewer.name): \(line); \(after)"
        ))
      return TurnHad(end: .done)
    case .quotaSpent:
      if !ended.failure.isEmpty { say(.passed(saidOfASpentQuota + ended.failure)) }
      say(.passed("one-gate review: \(reviewer.name)'s quota is spent, \(unsaid)"))
      return TurnHad(end: .quotaSpent)
    case .failed(_, let why):
      let cause = onOneLineWithoutKeys(ended.failure.isEmpty ? why : ended.failure)
      return TurnHad(end: .failed, failure: "the review failed, as \(cause), \(unsaid)")
    case .atTheBound(_, let minutes):
      let points = ended.given.points.count
      let kept =
        points > 0
        ? "the \(points) point\(points == 1 ? "" : "s") that the reviewer had written by then \(points == 1 ? "is a finding" : "are findings")"
        : "no point is kept"
          + (ended.failure.isEmpty ? "" : ", as \(onOneLineWithoutKeys(ended.failure))")
      return TurnHad(
        end: .failed,
        failure:
          "the review was ended at its bound of \(minutes) minutes, before the range was read whole, \(unsaid); \(kept)"
      )
    }
  }
}
