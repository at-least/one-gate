import Foundation

/// The paths that may hold secrets, which no reviewer is given, and the folders an agent takes a workspace's own rules
/// from: left out of the tree a review reads. A folder ends in /.
package let leftOutOfAReview = [
  "secrets/", ".ssh/", "*.env*", "*id_rsa*", "*id_ed25519*", "*id_ecdsa*", "*credentials*",
  "*keys.json*", "*.pem", "*.key", "*.p12", "*.pfx", "*.jks", "*.keystore", ".agents/", ".agent/",
  ".gemini/", ".claude/", ".mcp.json",
]

/// git's pathspecs of `leftOutOfAReview`, at any depth: the paths themselves, or each with `exclude` to leave them out
/// of what a git command reads.
func leftOutPathspecs(excluding: Bool) -> [String] {
  leftOutOfAReview.map {
    let magic = excluding ? "exclude,glob" : "glob"
    return $0.hasSuffix("/") ? ":(\(magic))**/\($0)**" : ":(\(magic))**/\($0)"
  }
}

/// A document: a file whose name ends in .md, .markdown, .txt, .rst or .adoc, or any file under a folder named docs or
/// doc. A commit whose every file is one, and which changes a plan, is reviewed as a plan.
func isADocument(_ path: String) -> Bool {
  path.firstMatch(of: /(\.(md|markdown|txt|rst|adoc)$|(^|\/)docs?\/)/) != nil
}

/// A plan, as the gate's check of plans reads one: a Markdown file in `plansFolder`.
func isAPlan(_ path: String) -> Bool {
  path.hasPrefix(plansFolder) && (path.hasSuffix(".md") || path.hasSuffix(".markdown"))
}

/// What a review gave, in OneGate's own words: a note is on origin, which may be public, and holds nothing a reviewer
/// wrote.
enum ReviewEnd: Equatable {
  case points(Int)
  case quotaSpent
  case failed(String)
}

/// The line a plan's review appends to the note of the commit it reviewed, which the check of plans reads
/// (`isAFinishedPlanReview`, `isAPlanReviewWithNoQuota`): `<reviewer> <model> plan <parent>..<commit> <points>`, or
/// `failed: <why>` in place of the points; the parent is `<commit>^`, or `none` for a first commit.
func planNoteLine(
  _ reviewer: Reviewer, commit: String, isFirst: Bool, end: ReviewEnd
) -> String {
  let given =
    switch end {
    case .points(let points): String(points)
    case .quotaSpent: "failed: \(reviewer.name)'s quota is spent"
    case .failed(let why):
      "failed: " + onOneLineWithoutKeys(why)
    }
  return
    "\(reviewer.name) \(reviewer.model) plan \(isFirst ? "none" : "\(commit)^")..\(commit) \(given)"
}

/// Where a review's points stand, by which the count of its last line is checked.
enum PointsOfAReview {
  /// Each under a heading `### <n>. <title>` of the answer, as `planPrompt` asks.
  case headings
  /// Each in a file of its own, which `foundAnswer` counts.
  case files
}

/// Whether a reviewer came to its own end: no bound and no signal ended it. Its sandbox gives a signal's end as a status,
/// 128 and the signal's number by catatonit, and 255 by systemd-run where the signal ended the unit's first program. The
/// unit's own time is past this program's bound, so none ends by it.
private func endedByItself(_ end: End) -> Bool {
  switch end {
  case .exited(let status): status <= 128
  case .signaled, .stoppedByThisProcess: false
  }
}

/// How a review ended, from its answer, which is its standard output: the count its last line gives where it exited 0,
/// which has to be that of its points where they are `headings`, and 0 beside no line that begins as a heading of any form;
/// else a spent quota where it ended by itself and the last lines of either stream say so, as which one an agent says it
/// on is its own; else a failure in OneGate's words. Any answer may quote the words of a spent quota, so they are read in
/// none that was cut short by a bound or a signal, and on the errors alone where the answer had begun its points. The words
/// `notSignedIn` are read there too, and are no end of a review: `NotSignedIn` is thrown by them.
func reviewEnd(
  _ ended: End, answer: String, errors: String, quotaSpent: String, notSignedIn: String?,
  pointsAre place: PointsOfAReview
) throws(NotSignedIn) -> ReviewEnd {
  func linesSaid(_ text: String) -> [Substring] {
    text.split(separator: "\n").filter { !$0.allSatisfy(\.isWhitespace) }
  }
  let said = linesSaid(answer)
  let last = said.last ?? ""
  // in any form a reviewer may give it, as `## 1. A` or `### 1) A`
  let begunPoints = said.count { $0.prefixMatch(of: /\s*#+\s*[0-9]/) != nil }
  if ended == .exited(0), let count = last.wholeMatch(of: /\s*Points raised: ([0-9]+)\s*/) {
    guard let points = Int(count.output.1) else {
      return .failed(
        "its last line gives a count of \(count.output.1.count) digits, which is no count of points"
      )
    }
    let headings = said.count { $0.wholeMatch(of: /### [0-9]+\. .*\S.*/) != nil }
    guard place == .files || headings == points else {
      return .failed(
        "its last line says \(points) points, and it holds \(headings) headings ### <n>. <title>")
    }
    guard place == .files || points > 0 || begunPoints == 0 else {
      return .failed(
        "its last line says 0 points, and lines of it begin as a point's heading does, with #s and a number: "
          + "\(begunPoints)")
    }
    return .points(points)
  }
  // the last thing such a reviewer says, while a review quotes the words of its plan anywhere
  let lastSaid = (begunPoints == 0 ? said : []).suffix(3) + linesSaid(errors).suffix(3)
  if endedByItself(ended) {
    if lastSaid.contains(where: { $0.contains(quotaSpent) }) { return .quotaSpent }
    if let notSignedIn, let line = lastSaid.last(where: { $0.contains(notSignedIn) }) {
      throw NotSignedIn(line: String(line))
    }
  }
  guard ended == .exited(0) else { return .failed("the reviewer ended with \(ended.whatHappened)") }
  guard !last.isEmpty else {
    return .failed(
      "the reviewer ended with \(ended.whatHappened) and wrote nothing on standard output, where its answer is read"
        + (errors.isEmpty
          ? ", nor on standard error" : ": what it wrote is on standard error alone"))
  }
  return .failed("its answer does not end with the line Points raised: <n>")
}

/// The reviewer's program was started and says that it is not signed in, by `Agent.notSignedIn`. It read nothing, so that this is
/// no end of a review, and nothing of it is noted, written as a finding or told to a session: it is a fault of the machine, or
/// of that one sandbox alone.
struct NotSignedIn: Error, Equatable, CustomStringConvertible {
  /// The line of its output that says so.
  let line: String

  var description: String {
    "the reviewer was started and read nothing, as it says that it is not signed in: "
      + "\(cutWithoutKeys(line, to: .firstCharacters(400)).text): look at whether its sign-in on this machine still serves, by "
      + "starting its program there by hand; where it does, nothing is to be mended, as the copy in this one sandbox alone did not"
  }
}

/// The prompt: the machine's words, then what is reviewed and how to answer, which OneGate reads.
func planPrompt(
  own: String, repository: String, commit: String, plans: [String], closed: ClosedHosts?
) -> String {
  let leftOut = leftOutOfAReview.joined(separator: " ")
  return own.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n" + """
    The repository is \(repository), and the commit \(commit) adds or changes its plan\(plans.count == 1 ? "" : "s") \
    \(plans.joined(separator: ", ")). Your working folder is the repository at that commit, read-only, with the paths \
    that may hold secrets left out (\(leftOut)).\(closed.map { "\n\n\($0.told)" } ?? "")

    Start each point with a heading line of its own, `### <n>. <one-line title>`, numbered from 1 in order, and begin \
    no other line with #s and a number: an answer with more or fewer points than its last line says is a failed review. Nothing \
    found is a normal answer. The last line of your answer is `Points raised: <n>`, the number of points (0 for \
    nothing found).
    """
}

/// How long a plan's turn may run.
let reviewBound = 45 * 60

/// The names of the reviewers of a plan whose review failed, each said before.
struct ReviewersThatDidNotFinish {
  var failed: [String] = []
  /// Those of them, and of those whose quota was spent, of whose end no note is on origin.
  var notNoted: [String] = []
}

/// What one reviewer gave of a plan, and what of it is on origin.
enum AnswerOnAPlan: Equatable, Sendable {
  /// Noted, whether or not its points were told.
  case finished
  /// It did not finish, and a line of the reviewer on origin says so already, by whichever machine: the plan waits for the
  /// others.
  case unfinishedAndNoted
  /// It may have finished, and is on origin in no note.
  case notNoted
  /// Noted nowhere yet, as no other reviewer may be left to ask first.
  case quotaSpent
  /// Alike: `why` as the note says it, and as a person is `told`.
  case failed(why: String, told: String)

  /// Whether it says that a review did not finish, and nothing on origin says so yet.
  var isToBeNoted: Bool {
    switch self {
    case .quotaSpent, .failed: true
    case .finished, .unfinishedAndNoted, .notNoted: false
    }
  }
}

/// How a reviewer is asked to review a plan: what of its notes is looked at, and what is noted here.
enum PlanAsked {
  /// Someone asks for it, whatever is noted.
  case now
  /// Where on the commit stands no line of the reviewer for a plan, and none of another's review that finished, once the lock
  /// is held.
  case unlessNoted
  /// Alike, and as another machine may review it too, nothing is noted or told where such a line stands on origin as the note
  /// is written; the reviewer's own are looked at anew for each push of it (`appendNote`). A failure is noted here, as it holds the work back in any
  /// case, and a spent quota by nobody: the gate takes its note for an answer, which it is once no reviewer is left to ask.
  case alone

  /// What is run again where origin did not take the note.
  fileprivate func command(of plan: PlanToReview, by reviewer: Reviewer) -> String {
    self == .alone
      ? NamedReview(reviewer: reviewer.name, kind: .plan(commit: plan.commit)).command
      : "one-gate review plan \(plan.commit)"
  }
}

/// The plan reviewed by one reviewer, under the plan's lock, and a review that finished noted at once, its points then told to
/// the repository's session. An error past a review that finished is thrown: `PointsNotTold` where the note says so already,
/// and else one of the note; how far it came is told to `reaches`. Where by the way it is `asked` for the lines on the commit
/// leave this reviewer nothing to do, that is said, and nil where a review of the plan finished.
func answerOnAPlan(
  _ plan: PlanToReview, by reviewer: Reviewer, as agent: Agent, shown: [String], home: String,
  _ asked: PlanAsked, bound: Int, reaches: (StageOfATurn) -> Void, say: (Line) -> Void
) throws -> AnswerOnAPlan? {
  try inTurn(.plan(commit: plan.commit), of: plan.repository, home: home, say: say) {
    if asked != .now, let stands = try answerThatStands(on: plan, for: reviewer.name, say: say) {
      return stands == .finished ? nil : stands
    }
    let answer = plan.answer(of: reviewer, home: home)
    /// The note of a review that finished, kept until origin has it: said as the run leaves it, where it did not get there.
    var kept: KeptReview?
    defer { kept?.saysWhereItStays(say: say) }
    /// Whether it was noted, which one that is `alone` is not where another machine's line stands by then.
    func note(_ end: ReviewEnd) throws -> Bool {
      reaches(.writing(isOfAReviewer: true))
      if asked == .alone, let line = try lineThatAnswers(plan, for: reviewer.name, say: say) {
        say(
          .passed(
            "one-gate review: nothing of this review is noted or told, as another machine noted it meanwhile: \(line); the "
              + "answer of this one is \(answer)"))
        return false
      }
      if case .points(let points) = end {
        kept = keptIfItCanBe(say: say) {
          try KeptReview.keep(
            in: KeptReview.folder(ofTheReviewAnsweredIn: answer), repository: plan.repository,
            reviewer: reviewer.name, commit: plan.commit,
            lines: [planNoteLine(reviewer, commit: plan.commit, isFirst: plan.isFirst, end: end)],
            change: ChangeOfFindings([], message: ""),
            tell: points > 0
              ? try message(of: points, of: plan, by: reviewer, home: home).said : nil)
        }
      }
      let isNoted = try OneGate.note(
        end, on: plan, by: reviewer, home: home, again: asked.command(of: plan, by: reviewer),
        sending: kept?.folder,
        unless: asked == .alone ? { isOfAPlan($0, by: reviewer.name) } : { _ in false }, say: say)
      kept?.remove(say: say)
      if isNoted { reaches(.noted) }
      return isNoted
    }
    /// The answer of a review that failed, noted before where nobody waits for the other reviewers'.
    func failed(as why: String, told: String) throws -> AnswerOnAPlan? {
      guard asked == .alone else { return .failed(why: why, told: told) }
      do {
        if try note(.failed(why)) { return .failed(why: why, told: told) }
      } catch {
        try refuseIfInterrupted()
        throw Refused("the review failed, as \(told), and \(error)")
      }
      say(.passed("one-gate review: the review that is left had failed here, as \(told)"))
      return nil
    }
    try fetchForReviews(plan.root, say: say)
    let closed = try closedHosts(of: plan.root, to: reviewer, say: say)
    let end: ReviewEnd
    reaches(.reviewing)
    do {
      end = try reviewed(
        plan, by: reviewer, as: agent, shown: shown, closed: closed, home: home, bound: bound,
        say: say)
    } catch {
      try refuseIfInterrupted()
      if error is NotSignedIn { throw error }
      // the note is on origin, which may be public, and an error's words may name the machine's folders
      return try failed(as: "OneGate could not run it or read its answer", told: "\(error)")
    }
    switch end {
    case .points(let points):
      do {
        guard try note(end) else { return nil }
      } catch  where interruptingSignal != nil && points > 0 {
        throw PointsNotTold(
          description:
            "whether the review is noted is not known, as a signal ended that, and its points were not told: send "
            + "\(answer) to the session of \(plan.repository)")
      }
      try tell(points, of: plan, by: reviewer, as: agent, home: home, say: say)
      return .finished
    case .quotaSpent: return .quotaSpent
    case .failed(let why):
      return try failed(as: why, told: "\(why): read \(answer) and mend what it shows")
    }
  }
}

func isOfAPlan(_ line: String, by reviewer: String) -> Bool {
  isOfAPlan(line) && line.hasPrefix("\(reviewer) ")
}

/// The line of origin's notes, fetched for it, that leaves `reviewer` nothing to do about the plan: one of a review of it that
/// anybody finished, or else one of its own for it.
private func lineThatAnswers(_ plan: PlanToReview, for reviewer: String, say: (Line) -> Void) throws
  -> String?
{
  try fetchReviewNotes(repository: plan.root, bound: networkBound, say: say)
  let lines = try reviewLines(of: plan.commit, repository: plan.root)
  return lines.first(where: isAFinishedPlanReview) ?? lines.last { isOfAPlan($0, by: reviewer) }
}

/// What such a line says, which is said: `.finished`, by whichever reviewer, or that this one's did not finish, which leaves
/// the plan to the others. nil where none stands.
func answerThatStands(on plan: PlanToReview, for reviewer: String, say: (Line) -> Void) throws
  -> AnswerOnAPlan?
{
  guard let line = try lineThatAnswers(plan, for: reviewer, say: say) else { return nil }
  let when = try notedAt(line, in: plan.root)
  say(
    .passed(
      "one-gate review: a line for the plan of \(plan.commit) stands already, so \(reviewer) does not review it: \(line)\(when)"
    ))
  return isAFinishedPlanReview(line) ? .finished : .unfinishedAndNoted
}

/// The refusal of a run whose review of a plan failed, once that is noted.
func refusal(ofAFailedPlan told: String) -> String {
  "the review failed, which is noted, as \(told)"
}

/// Notes what each reviewer's review of a plan ended with that did not finish, once no other is left to ask: the failures
/// first, then each spent quota, where no review is without a note that it would speak for. `unasked` are those that could
/// still read the plan, of which none is left where one finished it: while there is one, a spent quota is noted nowhere.
func noteWhatDidNotFinish(
  of plan: PlanToReview, _ answers: [(reviewer: Reviewer, answer: AnswerOnAPlan)],
  unasked: [String], home: String, say: (Line) -> Void
) throws -> ReviewersThatDidNotFinish {
  var unfinished = ReviewersThatDidNotFinish()
  var unnoted = answers.filter { $0.answer == .notNoted }.map(\.reviewer.name)
  for (reviewer, answer) in answers {
    guard case .failed(let why, let told) = answer else { continue }
    unfinished.failed += try failing(of: [reviewer], say: say) {
      unnoted.append($0.name)
      let again = PlanAsked.now.command(of: plan, by: $0)
      _ = try note(.failed(why), on: plan, by: $0, home: home, again: again, say: say)
      unnoted.removeLast()
      throw Refused(refusal(ofAFailedPlan: told))
    }
  }
  let failedWithoutANote = Set(unnoted)
  unfinished.notNoted = answers.filter {
    $0.answer != .notNoted && failedWithoutANote.contains($0.reviewer.name)
  }.map(\.reviewer.name)
  let spent = answers.filter { $0.answer == .quotaSpent }.map(\.reviewer)
  if !unasked.isEmpty {
    for reviewer in spent {
      unfinished.notNoted.append(reviewer.name)
      say(
        .passed(
          "one-gate review: \(reviewer.name)'s quota is spent, which is not noted, as the gate would let the work through "
            + "by it while \(unasked.joined(separator: ", ")) could still read the plan"))
    }
    return unfinished
  }
  for reviewer in spent {
    unfinished.notNoted.append(reviewer.name)
    unfinished.failed += try failing(of: [reviewer], say: say) {
      let again = PlanAsked.now.command(of: plan, by: $0)
      guard unnoted.isEmpty else {
        throw Refused(
          "its quota is spent, which is not noted, as the gate would let the work through by it while the review by "
            + "\(unnoted.joined(separator: ", ")) has no note: once that is mended, run \(again) again"
        )
      }
      _ = try note(.quotaSpent, on: plan, by: $0, home: home, again: again, say: say)
      unfinished.notNoted.removeLast()
    }
  }
  return unfinished
}

/// What the gate does with the work on each plan of the commit, which goes by the notes of the commit that added the
/// plan, another one where this commit changes it. Of `reviewers`, those that the machine's file gives.
func sayWhatTheGateDoes(
  with plan: PlanToReview, by reviewers: [Reviewer], say: (Line) -> Void
) throws {
  let givenOut = reviewers.filter { $0.agent == nil }.map(\.name).joined(separator: ", ")
  let exceptThose =
    givenOut.isEmpty
    ? ""
    : ", but one by \(givenOut) that has a line on that commit already: this machine gives those to a command, by which none "
      + "is made twice, so run it on the machine that makes them"
  try fetchReviewNotes(repository: plan.root, bound: networkBound, say: say)
  for path in plan.plans {
    let added = try commitThatAdded(path, inHistoryOf: plan.commit, repository: plan.root)
    let short = added.prefix(12)
    switch NotedOnAPlan(lines: try reviewLines(of: added, repository: plan.root)) {
    case .finished:
      say(
        .passed(
          "one-gate review: the gate lets the work on \(path) through, by a finished review noted on \(short), which "
            + "added it"))
    case .noQuota:
      say(
        .passed(
          "one-gate review: the gate lets the work on \(path) through, as each quota is spent by the notes on "
            + "\(short), which added it"))
    case .unfinished:
      say(
        .failed(
          "one-gate review: the gate holds the work on \(path) back, as no finished review is noted on \(short), which "
            + "added it: once what is said above is mended, one-gate review plan \(added) has it reviewed\(exceptThose)"
        ))
    }
  }
}

/// Why a commit is reviewed as no plan, in the words of a refusal.
enum NoPlanToReview: Error, CustomStringConvertible {
  /// No branch of origin holds it, any more or yet.
  case notOnOrigin(String)
  /// Whatever origin holds, no review reads it as a plan.
  case ofNoPlan(String)

  var description: String {
    switch self {
    case .notOnOrigin(let why), .ofNoPlan(let why): why
    }
  }
}

/// A plan as a pushed commit of documents alone adds or changes it.
struct PlanToReview {
  let commit: String
  let isFirst: Bool
  let plans: [String]
  let root: String
  let repository: String

  /// Refused with `NoPlanToReview` where origin holds no such commit in the checkout `root`, whose origin was fetched, or the
  /// commit is none of a plan.
  init(_ given: String, in root: String, of repository: String) throws {
    guard
      let commit = try commitNamed(given, whichTells: "whether \(given) is a commit", in: root)
    else {
      throw NoPlanToReview.notOnOrigin(
        "there is no commit \(given) in \(root): push it, fetch it, then run the command again")
    }
    let branches = try OneGate.answer(
      git(["branch", "--remotes", "--contains", commit, "--format=%(refname)"]), in: root)
    guard branches.split(separator: "\n").contains(where: { $0.hasPrefix("refs/remotes/origin/") })
    else {
      throw NoPlanToReview.notOnOrigin(
        "commit \(commit.prefix(12)) is on no branch of origin: push it, then run the command again"
      )
    }
    let parents =
      try OneGate.answer(git(["rev-list", "--parents", "-n", "1", commit]), in: root)
      .split(separator: " ").count - 1
    guard parents <= 1 else {
      throw NoPlanToReview.ofNoPlan(
        "commit \(commit.prefix(12)) is a merge, whose files no review reads as a plan: add the plan in a commit of its "
          + "own")
    }
    let files = try OneGate.answer(
      git([
        "diff-tree", "-r", "--root", "--no-commit-id", "--name-only", "-z", "--no-renames", commit,
      ]),
      in: root
    ).split(separator: "\0").map(String.init)
    let plans = files.filter(isAPlan)
    let others = files.filter { !isADocument($0) }
    guard !plans.isEmpty, others.isEmpty else {
      throw NoPlanToReview.ofNoPlan(
        plans.isEmpty
          ? "commit \(commit.prefix(12)) changes no plan, a Markdown file in \(plansFolder): give the commit that "
            + "added the plan, which git log --diff-filter=A --format=%H -- \(plansFolder) names"
          : "commit \(commit.prefix(12)) also changes \(others.joined(separator: ", ")), which are no documents: a "
            + "plan is reviewed in a commit of documents alone, so delete it in a commit, add it again in a commit of "
            + "its own, push that, and review that commit")
    }
    self.commit = commit
    self.isFirst = parents == 0
    self.plans = plans
    self.root = root
    self.repository = repository
  }

  /// The file its review by `reviewer` keeps the answer in.
  func answer(of reviewer: Reviewer, home: String) -> String {
    "\(home)/\(reviewsFolderInHome)/\(repository)/\(commit)-plan-\(reviewer.name).txt"
  }
}

/// The names of `reviewers` whose `work` failed, each in its turn: a failure is said and leaves the others theirs.
private func failing(
  of reviewers: [Reviewer], say: (Line) -> Void, _ work: (_ reviewer: Reviewer) throws -> Void
) throws -> [String] {
  var failed: [String] = []
  for reviewer in reviewers {
    do { try work(reviewer) } catch {
      let status = interruptedStatus
      // a signal's own line is the last one, and says nothing of the points
      if status == nil || error is PointsNotTold {
        say(.failed("one-gate review: \(reviewer.name): \(error)"))
      }
      if let status { throw Refused("ended by a signal", end: .exited(status)) }
      failed.append(reviewer.name)
    }
  }
  return failed
}

/// What has one review at a time on a machine, whichever reviewer makes it.
enum ReviewsInTurn {
  /// The ranges of a repository that are that system's and the parts of its paths, together: the next one is told by what
  /// the last one noted. The other system's wait for none of them.
  case rangesAndParts(GateSystem)
  /// One plan, which waits for no range.
  case plan(commit: String)
  /// The range of a branch that ends at that commit, by that reviewer on that system: it waits for no daily range and holds
  /// none up.
  case branch(commit: String, reviewer: String, system: GateSystem)
}

/// What the name of a lock has for a review on `system`: none for Linux, whose locks are named as they were before macOS had
/// its own.
private func ofALock(for system: GateSystem) -> String {
  system == .linux ? "" : "-\(system.reviewName)"
}

/// `work` as the one review of its kind of `repository` at a time on this machine, so that a call by hand and the timer's run
/// never review one range twice. Reviews of other repositories go on beside it.
func inTurn<Made>(
  _ reviews: ReviewsInTurn, of repository: String, home: String, say: (Line) -> Void,
  _ work: () throws -> Made
) throws -> Made {
  let locks = "\(home)/\(locksFolderInHome)"
  try FileManager.default.createDirectory(atPath: locks, withIntermediateDirectories: true)
  let (lock, what) =
    switch reviews {
    case .rangesAndParts(let system):
      (
        "reviews\(ofALock(for: system))",
        "the reviews of \(repository)\(system == .linux ? "" : " on \(system.rawValue)")"
      )
    case .plan(let commit):
      (
        "review-plan-\(commit.prefix(12))",
        "the reviews of the plan \(commit.prefix(12)) of \(repository)"
      )
    case .branch(let commit, let reviewer, let system):
      (
        "review-branch-\(commit.prefix(12))-\(reviewer)\(ofALock(for: system))",
        "the review of the branch at \(commit.prefix(12)) of \(repository) by \(reviewer)"
          + (system == .linux ? "" : " on \(system.rawValue)")
      )
    }
  return try whileHolding("\(locks)/\(lock)@\(repository).lock", what: what, say: say, work)
}

/// Refuses, before any review is begun, what is wrong with the machine for every one of them.
func refuseWhatIsMissing(for reviewers: [Reviewer], shown: [String], home: String) throws {
  try refuseFilesThatAreMissing(for: reviewers, shown: shown, home: home)
  try refuseProgramsThatNoSandboxHolds(for: reviewers, shown: shown)
}

/// Refuses what the machine's file names and is not on the machine as it is to be, by a look at each path alone. Of one whose
/// reviews are given to a command nothing is asked here, and of `shown` nothing where that is each of them.
func refuseFilesThatAreMissing(for reviewers: [Reviewer], shown: [String], home: String) throws {
  for reviewer in reviewers {
    guard let agent = reviewer.agent else { continue }
    try refuseWhatIsMissing(for: agent, of: reviewer.name, home: home)
  }
  guard reviewers.contains(where: { $0.agent != nil }) else { return }
  if let its = shown.first(where: {
    ReviewSandbox.place(of: $0) == ReviewSandbox.place(of: home)
  }) {
    throw Refused(
      "\"shown\" of the machine's file \(reviewFileInHome) names \(its), the home folder, in whose place a reviewer has one of its "
        + "own: take the path out of \"shown\", and name each folder of the machine's tools in it")
  }
  try refuseShownThatAreMissing(shown)
}

/// Refuses a machine on which no sandbox starts, or whose sandbox lacks a program that a reviewer's first line names, by one
/// sandbox that is started for it, and none where none of them reviews here.
func refuseProgramsThatNoSandboxHolds(for reviewers: [Reviewer], shown: [String]) throws {
  let named = try reviewers.compactMap { reviewer in
    try reviewer.agent.map {
      (reviewer.name, $0.program, try programsNamedToRun(theScript: $0.program))
    }
  }
  guard !named.isEmpty else { return }
  let missing = try programsNotInASandbox(Set(named.flatMap(\.2)).sorted(), shown: shown)
  // else each review by it would be noted as one that failed
  for (reviewer, itsProgram, programs) in named {
    guard let program = programs.first(where: missing.contains) else { continue }
    throw Refused(
      "the machine's file \(reviewFileInHome) gives the reviewer \(reviewer) the program \(itsProgram), whose "
        + "first line names \(program) to run it, which is not in a review's sandbox: install it, or where it stands "
        + "outside the system's own folders give its folder among \"shown\" in that file")
  }
}

/// The programs a script's first line names to run it: the one after `#!` and, where that is env, the one env is to look
/// for on the PATH, but behind an option of env's other than -S, as an option may take the word after it. None for a
/// program that is no script.
func programsNamedToRun(theScript file: String) throws -> [String] {
  guard let first = try firstLines(ofFile: file).first, first.hasPrefix("#!") else { return [] }
  let words = first.dropFirst(2).split { $0 == " " || $0 == "\t" }.map(String.init)
  guard let program = words.first else { return [] }
  guard (program as NSString).lastPathComponent == "env",
    let named = words.dropFirst().first(where: { $0 != "-S" && !$0.contains("=") }),
    !named.hasPrefix("-")
  else { return [program] }
  return [program, named]
}

/// Refuses a reviewer whose program, prompts or copied files are no files on this machine, whose program may not be
/// run, or whose variables one-gate was not started with, as systemd-run leaves out in silence a variable it is to pass
/// on and does not find.
private func refuseWhatIsMissing(for agent: Agent, of reviewer: String, home: String) throws {
  let missing = agent.environment.values.sorted().filter {
    (environmentOfTheGate[$0] ?? "").isEmpty
  }
  guard missing.isEmpty else {
    throw Refused(
      "the machine's file \(reviewFileInHome) gives the reviewer \(reviewer) the variables "
        + "\(missing.joined(separator: " ")), which this command was not started with: start it with each in its "
        + "environment, by the program that keeps this machine's keys")
  }
  for file in agent.copied where !FileManager.default.fileExists(atPath: "\(home)/\(file)") {
    throw Refused(
      "there is no \(home)/\(file), which the machine's file names for \(reviewer) to be copied: sign it in on "
        + "this machine first where it is its sign-in, else write the file")
  }
  for (key, path) in [
    ("program", agent.program), ("plan-prompt", agent.planPrompt),
    ("range-prompt", agent.rangePrompt),
  ] {
    guard path.hasPrefix("/"), FileManager.default.isReadableFile(atPath: path), !isFolder(path)
    else {
      throw Refused(
        "the machine's file \(reviewFileInHome) gives the reviewer \(reviewer) the \(key) \(path), which is no file by its whole path "
          + "on this machine: write the path of the file")
    }
  }
  // else each review by it would be noted as one that failed
  guard FileManager.default.isExecutableFile(atPath: agent.program) else {
    throw Refused(
      "the machine's file \(reviewFileInHome) gives the reviewer \(reviewer) the program \(agent.program), which "
        + "this user may not run: \(typedInAShell(["chmod", "+x", agent.program])), or write the path of its program"
    )
  }
}

/// The plan reviewed by one reviewer, its answer kept.
private func reviewed(
  _ plan: PlanToReview, by reviewer: Reviewer, as agent: Agent, shown: [String],
  closed: ClosedHosts?, home: String, bound: Int, say: (Line) -> Void
) throws -> ReviewEnd {
  let began = ContinuousClock.now
  say(
    .passed(
      "one-gate review: the plan of \(plan.commit) in \(plan.root), by \(reviewer.name) (\(reviewer.model))"
    ))
  try removeWhatEndedReviewsLeft(home: home, say: say)
  return try withAReviewsFolder(home: home, say: say) { folder in
    let tree = "\(folder)/tree"
    try FileManager.default.createDirectory(atPath: tree, withIntermediateDirectories: true)
    try writeTreeForReview(of: plan.commit, in: plan.root, into: tree)
    let prompt = planPrompt(
      own: try textOfAll(ofFile: agent.planPrompt),
      repository: plan.repository, commit: plan.commit, plans: plan.plans, closed: closed)
    let layout = ReviewSandboxLayout(of: plan.repository, in: try folderInSandbox(folder))
    let answer = try runReviewer(
      reviewer.name, as: agent, prompt: prompt, shown: shown, closed: closed,
      mounts: [Mount(on: tree, at: layout.plan, readOnly: true)],
      workdir: layout.plan, pointsAre: .headings, bound: bound, home: home, folder: folder,
      say: say)
    let file = plan.answer(of: reviewer, home: home)
    try FileManager.default.createDirectory(
      atPath: folderHolding(file), withIntermediateDirectories: true)
    try Data(answer.kept.utf8).write(to: URL(fileURLWithPath: file))
    say(
      .passed(
        "one-gate review: \(reviewer.name) ended, its answer \(file) (\(seconds(since: began))s)")
    )
    return answer.end
  }
}

private func note(
  _ end: ReviewEnd, on plan: PlanToReview, by reviewer: Reviewer, home: String, again: String,
  sending folder: String? = nil, unless isAnothers: (_ line: String) -> Bool = { _ in false },
  say: (Line) -> Void
) throws -> Bool {
  let line = planNoteLine(reviewer, commit: plan.commit, isFirst: plan.isFirst, end: end)
  let isNoted = try appendNote(
    [line], on: plan.commit, of: reviewer, in: plan.root, again: again, sending: folder,
    // of one that a command had made the answer is on the machine that made it
    answer: reviewer.agent.map { _ in plan.answer(of: reviewer, home: home) }, unless: isAnothers,
    say: say)
  if isNoted {
    say(
      .passed("one-gate review: noted on origin's \(reviewNotesOnOrigin)\(reviewer.name): \(line)"))
  }
  return isNoted
}

/// The most UTF-16 units of an answer that are told, whose bytes are three times as many at the most: the message is one
/// word of a command, and Linux starts no program with a word of 128 KiB. It leaves room for what a program that tells
/// writes around the message, as one that sends it on by a command of its own.
private let toldOfAnAnswer = 32 * 1024

/// The points of a review that is noted as finished, and so not made again, did not reach the repository's session, or may
/// not have: `failing` says it after a signal too, as nothing else tells anyone to send them.
struct PointsNotTold: Error, CustomStringConvertible {
  let description: String
}

/// What is to be done about a message that a session did not take, in words that end the sentence which says so.
struct MendOfAMessageNotTold {
  /// Where nothing of it was sent.
  let notSent: String
  /// Where the session may have it.
  let notKnown: String

  /// Of a message that no command sends again: `toSend` is sent to the session of `repository` by hand.
  static func sendingByHand(_ toSend: String, to repository: String) -> Self {
    Self(
      notSent: "send \(toSend) to the session of \(repository)",
      notKnown:
        "look first whether the session of \(repository) has them, and send it \(toSend) only where it has not"
    )
  }
}

/// `message` told to the session of `repository` by the program that the file gives `agent` for it, whose name is answered. Where
/// it did not take it, or may not have, that is thrown: `noted` is what the note says already, `what` the message is about,
/// and `mend` what is to be done then.
func tellTheSession(
  of repository: String, _ message: String, by agent: Agent, noted: String, what: String,
  mend: MendOfAMessageNotTold
) throws -> String {
  let words = agent.tell.map {
    $0 == "{repository}" ? repository : $0 == "{message}" ? message : $0
  }
  switch ToldASession(by: words, stoppingAfter: networkBound) {
  case .taken: return words[0]
  case .notSent(let why):
    // a refusal to start it may hold the whole message, one of its words
    throw PointsNotTold(
      description:
        "\(noted) is noted, and \(what) were not told: \(why.replacing(message, with: "{message}")); "
        + mend.notSent)
  case .notKnown(let why):
    throw PointsNotTold(
      description:
        "\(noted) is noted, and whether \(what) were told is not known: \(why.replacing(message, with: "{message}")); "
        + mend.notKnown)
  }
}

/// What the repository's session is told of the points of a finished review: the answer, or of one past `toldOfAnAnswer` its
/// beginning and the file that holds it whole, which it then `leavesOut` the rest of.
private func message(of points: Int, of plan: PlanToReview, by reviewer: Reviewer, home: String)
  throws -> (said: String, leavesOut: Bool)
{
  let answer = plan.answer(of: reviewer, home: home)
  let (beginning, leavesOut) = cutWithoutKeys(
    try textOfAll(ofFile: answer), to: .firstCharacters(toldOfAnAnswer))
  let host = shortHostName()
  let message =
    "A review of the plan \(plan.plans.joined(separator: ", ")) of \(plan.repository), commit "
    + "\(plan.commit.prefix(12)), by \(reviewer.name) (\(reviewer.model)), from one-gate review on "
    + "\(host). Weigh each point against the plan and the code, change the plan where one "
    + "holds, then build it. "
    + (leavesOut
      ? "Its answer is too long to be told whole: read the file \(answer) on \(host), which begins:\n\n"
      : "Its answer:\n\n")
    + beginning.trimmingCharacters(in: .whitespacesAndNewlines)
  return (message, leavesOut)
}

/// The points of a finished review told to the repository's session.
private func tell(
  _ points: Int, of plan: PlanToReview, by reviewer: Reviewer, as agent: Agent, home: String,
  say: (Line) -> Void
) throws {
  guard points > 0 else {
    return say(.passed("one-gate review: \(reviewer.name) raised no point, so nobody is told"))
  }
  let answer = plan.answer(of: reviewer, home: home)
  let (message, leavesOut) = try message(of: points, of: plan, by: reviewer, home: home)
  let program = try tellTheSession(
    of: plan.repository, message, by: agent, noted: "the review", what: "its points",
    mend: .sendingByHand(answer, to: plan.repository))
  say(
    .passed(
      leavesOut
        ? "one-gate review: of the answer with its \(points) points the beginning alone was told by \(program), as it is "
          + "too long, with the file that holds it whole, \(answer)"
        : "one-gate review: its \(points) points told by \(program)"))
}

/// Appends `lines` to the note of `commit` in origin's ref of the reviewer, as origin has it, and pushes that. After a push
/// that failed origin's ref is taken first: where it holds the commit, origin took the push and its answer was lost, so the
/// note is there. Where another push came first, by git's words or by what origin's ref is then, the lines are appended to
/// what it holds now and pushed again, for as long as `boundOfAReviewsPushes` says, with a pause between, in which the lock
/// of the clone's refs is let go. It is written in a ref of OneGate's own, deleted after, so that the checkout's own notes stay as they are
/// and a push that origin refuses leaves none. The refusal says what to run `again`, and where the review's `answer` is.
/// Whether they were appended: not where one of the lines that origin has on the commit as they are written `isAnothers`, of
/// the same review, which is said, as `saidOfIt` words it.
@discardableResult
func appendNote(
  _ lines: [String], on commit: String, of reviewer: Reviewer, in root: String, again: String,
  sending folder: String? = nil, answer file: String?,
  unless isAnothers: (_ line: String) -> Bool = { _ in false },
  saying saidOfIt: (_ line: String) -> String = saidOfAnothersNote,
  clock: ClockOfPushes = ClockOfPushes(), say: (Line) -> Void
) throws -> Bool {
  let ref = "\(reviewNotesOnOrigin)\(reviewer.name)"
  // what was kept is sent, and nothing is reviewed again for it
  let mend = folder.map { "run one-gate review send \($0)" } ?? "run \(again) again"
  var tries = TriesOfAPush(atMost: boundOfAReviewsPushes, by: clock)
  while true {
    let tried = try holdingTheRefsOfReviews(of: root, say: say) {
      try pushedNote(
        lines, on: commit, of: reviewer, in: root, mend: mend, answer: file, unless: isAnothers,
        saying: saidOfIt, say: say)
    }
    switch tried {
    case .noted:
      tries.saysThatItIsPushed("the note", say: say)
      return true
    case .anothers: return false
    case .lost(let said):
      let line =
        "one-gate review: another push to origin's \(ref) came first, so the note is written over what it holds now, "
        + "and pushed again"
      guard try tries.goesOnAfterALoss(saying: line, say: say) else {
        let answered = file.map { "; the review's answer is \($0)" } ?? ""
        throw Refused(
          "\(said); another push came first \(tries.lost) times in \(tries.took)s, as long as is tried: \(mend)"
            + answered)
      }
    }
  }
}

/// What is said of a review whose note is not written, as another's `line` of the same one stands on origin.
func saidOfAnothersNote(_ line: String) -> String {
  "nothing of this review is noted or told, as another machine noted it meanwhile: \(line)"
}

/// How one push of a note ended.
private enum TriedNote {
  case noted
  /// Nothing was written, as origin has another's line of the same review, which is said.
  case anothers
  /// Another push came first; the words say what was refused.
  case lost(String)
}

/// One push of `appendNote`, under the lock of the clone's refs.
private func pushedNote(
  _ lines: [String], on commit: String, of reviewer: Reviewer, in root: String, mend: String,
  answer file: String?, unless isAnothers: (_ line: String) -> Bool,
  saying saidOfIt: (_ line: String) -> String, say: (Line) -> Void
) throws -> TriedNote {
  let ref = "\(reviewNotesOnOrigin)\(reviewer.name)"
  let writing = "refs/notes/one-gate-review-writing/\(reviewer.name)"
  func written() throws -> String { try answer(git(["rev-parse", writing]), in: root) }
  /// The commit of origin's ref, which `writing` is made, nil where origin has no such ref.
  func takeOrigins() throws -> String? {
    _ = try attemptInOneLog(gitThatWritesRefs(["update-ref", "-d", writing]), in: root)
    let there = try answer(
      git(["ls-remote", "origin", ref]), in: root, stoppingAfter: networkBound)
    if there.isEmpty { return nil }
    _ = try answer(
      gitThatWritesRefs([
        "fetch", "--quiet", "--no-tags", "--refmap=", "origin", "+\(ref):\(writing)",
      ]),
      in: root, stoppingAfter: networkBound)
    return try written()
  }
  defer { deleteAWrittenRef(writing, in: root, say: say) }
  let there = try takeOrigins()
  if there != nil,
    let line = try linesOfTheNote(on: commit, in: writing, repository: root).first(
      where: isAnothers)
  {
    say(
      .passed(
        "one-gate review: \(saidOfIt(line))"
          + (file.map { "; the answer of this one is \($0)" } ?? "")))
    return .anothers
  }
  try inFolder { folder in
    // by a file, as Linux starts no program with a word of 128 KiB, and paths may stand in the lines
    let words = "\(folder)/lines"
    try Data(lines.joined(separator: "\n").utf8).write(to: URL(fileURLWithPath: words))
    _ = try answer(
      gitThatWritesRefs([
        "-c", "user.name=one-gate", "-c", "user.email=one-gate@localhost", "notes", "--ref",
        writing, "append", "--file", words, commit,
      ]), in: root)
  }
  let its = try written()
  let pushed = try attemptInOneLog(
    git(["push", "--quiet", "origin", "\(writing):\(ref)"]), in: root,
    stoppingAfter: networkBound)
  if pushed.end == .exited(0) { return .noted }
  try refuseIfInterrupted()
  let words = pushed.log
  let ended = "ended with \(pushed.end.whatHappened): \(why(words))"
  let said = "the note \(lines[0]) was not pushed to origin's \(ref): git push \(ended)"
  let answered = file.map { "; the review's answer is \($0)" } ?? ""
  let now: String?
  let isThere: Bool
  do {
    now = try takeOrigins()
    isThere =
      try now.map { try isReached(its, by: $0, called: "origin's \(ref)", in: root) } ?? false
  } catch {
    try refuseIfInterrupted()
    throw Refused(
      "\(said), unless origin took it all the same, which is not known, as \(error): \(mend) once that is "
        + "mended\(answered)")
  }
  if isThere {
    say(
      .passed(
        "one-gate review: \(saidOfAPushThatLanded(String(its.prefix(12)), on: "origin's \(ref)", ended))"
      ))
    return .noted
  }
  guard now != there || saysThatAnotherPushCameFirst(words) else {
    throw Refused("\(said); \(mend) once that is mended\(answered)")
  }
  return .lost(said)
}

/// Origin's branches and its review notes fetched into `clone`, so that the reviews read what origin holds.
func fetchForReviews(_ clone: String, say: (Line) -> Void) throws {
  try fetchBranches(of: clone, say: say)
  try fetchReviewNotes(repository: clone, bound: networkBound, say: say)
}

/// Origin's branches fetched into `clone`.
private func fetchBranches(of clone: String, say: (Line) -> Void) throws {
  _ = try holdingTheRefsOfReviews(of: clone, say: say) {
    do {
      return try answer(
        gitThatWritesRefs(["fetch", "--quiet", "--prune", "origin"]), in: clone,
        stoppingAfter: networkBound)
    } catch let refused as Refused where refused.end != nil {
      throw FetchOfOriginFailed(refused)
    }
  }
}

/// The commits of a clone that add a plan standing on a branch of origin, in a commit of documents alone, whose review nobody
/// finished, each with those of `reviewers` that have no line of one noted, by origin's notes as `fetchForReviews` fetched
/// them. One that failed is not asked again here, as its failure is to be mended first, nor one whose quota was spent, which
/// holds no work back, as each run would note it again while the quota stays spent.
func plansToReview(in clone: String, by reviewers: [String]) throws -> [(
  commit: String, by: [String]
)] {
  let branches = try answer(
    git(["for-each-ref", "--format=%(refname)", "refs/remotes/origin/"]), in: clone
  ).split(separator: "\n").map(String.init).filter { $0 != "refs/remotes/origin/HEAD" }
  var plans: [(commit: String, by: [String])] = []
  var looked: Set<String> = []
  for branch in branches {
    let standing = try answer(
      git(["ls-tree", "-r", "-z", "--name-only", branch, "--", plansFolder]), in: clone
    ).split(separator: "\0").map(String.init).filter(isAPlan)
    for plan in standing {
      let added = try commitThatAdded(plan, inHistoryOf: branch, repository: clone)
      guard !added.isEmpty, looked.insert(added).inserted else { continue }
      let parents =
        try answer(git(["rev-list", "--parents", "-n", "1", added]), in: clone)
        .split(separator: " ").count - 1
      let files = try answer(
        git([
          "diff-tree", "-r", "--root", "--no-commit-id", "--name-only", "-z", "--no-renames", added,
        ]),
        in: clone
      ).split(separator: "\0").map(String.init)
      // a merge, or a commit beside code, is refused by the gate with its own fix, and reviewed as no plan
      guard parents <= 1, !files.isEmpty, files.allSatisfy(isADocument) else { continue }
      let lines = try reviewLines(of: added, repository: clone)
      if lines.contains(where: isAFinishedPlanReview) { continue }
      let left = reviewers.filter { name in !lines.contains { isOfAPlan($0, by: name) } }
      if !left.isEmpty { plans.append((added, left)) }
    }
  }
  return plans
}
