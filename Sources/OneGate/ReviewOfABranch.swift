import Foundation

/// The word after `review` that asks for the review of a branch before it lands.
private let reviewOfABranch = "branch"

/// How `one-gate review branch` is called: the task that the branch was written for is on its standard input.
let usageOfABranchsReview =
  "\(reviewOfABranch) <branch> [\(byAReviewer) <name>] \(usageOfTheSystem) < <the task>"

/// Whether `words`, all that `one-gate` is given, ask for the review of a branch.
func asksForABranchsReview(_ words: [String]) -> Bool {
  words.starts(with: ["review", reviewOfABranch])
}

/// How `one-gate review branch` ended, by its exit status: a signal alone ends it otherwise, with 128 and its number.
enum EndOfABranchsReview: CaseIterable {
  case reviewed
  case refused
  case noEndCame
  case notOnOrigin
  case noReviewerStarted
  case noLongerToBeMade
  case quotasSpent
  case failed
  case pointsNotRead

  /// Each as that of `one-gate review one`, or of a command that is given reviews, whose end is the same.
  var status: Int32 {
    switch self {
    case .reviewed: EndOfOneReview.reviewed.status
    case .refused: EndOfOneReview.refused.status
    case .noEndCame: EndOfTheCommand.noEndCame.status
    case .notOnOrigin: EndOfOneReview.notOnOrigin.status
    case .noReviewerStarted: EndOfOneReview.noReviewerStarted.status
    case .noLongerToBeMade: EndOfOneReview.noLongerToBeMade.status
    case .quotasSpent: EndOfOneReview.quotaSpent.status
    case .failed: EndOfOneReview.failed.status
    case .pointsNotRead: EndOfOneReview.notToldAll.status
    }
  }

  /// As the last line says it, and README's table.
  var said: String {
    switch self {
    case .reviewed:
      "reviewed, now or before, and the lines before name each finding, or say that there is none"
    case .refused:
      "refused before any reviewer was asked: the words, the task, the branch, the machine's file, a fetch that failed, or a "
        + "reviewer that by the machine's file may not review what these writers wrote"
    case .noEndCame:
      "the review was started where a command had it made, or may have been, and its end did not come back: the same command "
        + "again finds that end on origin, or has the review made"
    case .notOnOrigin:
      "a review was made, and its end is not on origin: where a line before names a folder that keeps it, one-gate review "
        + "send of that folder, on the machine where it lies, sends it"
    case .noReviewerStarted:
      "no reviewer was started, or one that is not signed in and read nothing, as something is missing or failed that no wait "
        + "of this command mends: the lines before say what"
    case .noLongerToBeMade:
      "the branch moved on, landed or went meanwhile, so nothing is to be reviewed of what it was"
    case .quotasSpent: "the quota of each reviewer that was asked is spent"
    case .failed:
      "the review failed, or came to its bound before the branch was read whole, whose points until then are findings; nothing "
        + "of it is noted"
    case .pointsNotRead: "reviewed, but its findings could not be read here"
    }
  }

  fileprivate func told(of what: String, say: (Line) -> Void) -> Int32 {
    let line = "one-gate review: \(what): \(said) (exit status \(status))"
    say(self == .reviewed ? .passed(line) : .failed(line))
    return status
  }
}

/// What `one-gate review branch` is given by its words.
private struct BranchAsked {
  let branch: String
  let reviewer: String?
  let system: GateSystem?

  init(_ words: [String]) throws {
    guard let branch = words.first, !branch.isEmpty,
      let by = try ReviewerAndSystem(words.dropFirst())
    else {
      throw Refused(
        "one-gate review \(usageOfABranchsReview) is how it is called, and it was given "
          + (words.isEmpty ? "nothing" : typedInAShell(words)))
    }
    self.branch = branch
    (reviewer, system) = (by.reviewer, by.system)
  }
}

/// `reviewers`, the machine's file's in its order, as a branch of so many `commits` is given to them, each once the quota of
/// the one before it is spent: first those whose most of commits holds the range, then the others, the one with the highest
/// first, as the range is cut for none.
func inTheOrderOfABranch(_ reviewers: [Reviewer], commits: Int) -> [Reviewer] {
  let isLess = { (one: Reviewer) in one.rangeCommits < commits }
  return reviewers.filter { !isLess($0) }
    // of two alike the first of the file, which `sorted` does not promise
    + reviewers.filter(isLess).enumerated().sorted {
      ($1.element.rangeCommits, $0.offset) < ($0.element.rangeCommits, $1.offset)
    }.map(\.element)
}

/// The lines of a review that is asked for again and again, of which each is said once until another stands in its place.
struct LinesOfTries {
  private var before: Set<String> = []
  private var now: Set<String> = []
  /// How many of one try are held: past that a line is said each time.
  private let most = 200

  /// Whether the try before did not say `line` too, but for how long something took.
  mutating func isNew(_ line: String) -> Bool {
    let itself = line.replacing(/\([0-9]+s\)/, with: "")
    if now.count < most { now.insert(itself) }
    return !before.contains(itself)
  }

  mutating func beginAnother() { (before, now) = (now, []) }
}

/// `one-gate review branch <branch> [--reviewer <name>] [--system linux|macos] < <the task>`, `words` those after `branch`,
/// in a checkout: what origin's branch holds beyond the default one, reviewed as one range, which is never cut, before it
/// lands, and held against the task. The daily reviews' reviewers have it in the way of theirs (`turnHad`), by
/// `inTheOrderOfABranch`, or the one alone that is named: those that may have every commit of it by the machine's file
/// (`Reviewer.whyNotIts`).
///
/// Where the repository's gate runs on both systems and none is named, it has one review for each whose files the branch
/// changes, Linux's first, and ends as the first of them that did not end well, or as one that no reviewer could make.
///
/// It waits by itself for what a wait mends: a command that started nothing (`EndOfATurn.nothingStarted`) is asked again after
/// `TimesOfARun.untilABranchIsAskedAgain`, for as long as that is so. That wait is this call's own: it is written nowhere, and
/// the pauses of the daily reviews are not looked at. A fetch that fails while it waits is mended by a wait too, where the
/// network failed it (`WaitThroughFetches`), and any other error ends it as on the first try. Else it ends by the first end that a reviewer comes to, and goes on to
/// another entry after a spent quota alone. How it ended is said in the last line and is the exit status
/// (`EndOfABranchsReview`).
func reviewABranch(
  _ words: [String], in folder: String, home: String, times: TimesOfARun = TimesOfARun(),
  say: (Line) -> Void
) -> Int32 {
  var what = "the review of a branch"
  var stage = StageOfATurn.beforeTheReviewer
  func ended(_ end: EndOfABranchsReview, as why: (any Error)? = nil) -> Int32 {
    // a review that came to its end stands though its reader went, and any other signal's status is the program's
    if let status = interruptedStatus, why != nil || status != 128 + SIGPIPE {
      say(
        .failed(
          "one-gate review: \(what): a signal ended it (exit status \(status)), and \(stage.saidAfterASignal)"
        ))
      return status
    }
    if let why { say(.failed("one-gate review: \(why)")) }
    return end.told(of: what, say: say)
  }

  var hasAsked = false
  do {
    let asked = try BranchAsked(words)
    // whole, before any other program is asked for anything
    let task = try taskOfABranch(from: STDIN_FILENO, say: say)
    what = "the review of the branch \(asked.branch)"
    return ended(
      try during(what) {
        let machine = try ReviewMachineFile(home: home)
        let given = try machine.givenReviewers()
        try refuseAnUnknownReviewer(asked.reviewer, among: given, of: machine)
        let findings = try machine.findingsOrigin()
        let clone = try Repository(holding: folder).root
        let repository = try reviewedName(of: clone)
        try fetchForReviews(clone, say: say)
        let range = try rangeOfTheBranch(asked.branch, in: clone)
        let count = try commitsInOrder(of: range, in: clone).count
        say(
          .passed(
            "one-gate review: the branch \(asked.branch) of \(repository) is reviewed as the range \(range.words), "
              + "\(count) commit\(count == 1 ? "" : "s")"))
        hasAsked = true
        let (systems, areBoth) = try systemsOfTheBranch(
          range, asked: asked.system, in: clone, say: say)
        func review(on system: GateSystem) throws -> EndOfABranchsReview {
          var review = ReviewOfABranch(
            branch: asked.branch, range: range, system: system, task: task, clone: clone,
            repository: repository,
            shown: machine.shown, findings: findings, home: home, times: times, ofTheFile: given)
          if let end = try review.endOnOrigin(afterAFetch: false, say: say) { return end }
          var those = try ReviewersAsked(asked.reviewer, of: machine)
          if !given.allSatisfy(\.writers.mayHaveAll) {
            those = try those.only(
              thoseThatMayReview: "the branch \(asked.branch)",
              attributed(commitsInOrder(of: range, in: clone), in: clone),
              instead: {
                "one-gate review branch \(typedInAShell([asked.branch])) \(byAReviewer) \($0) < <the task>"
              }, say: say)
          }
          let named = those.inOrder.map(\.name).joined(separator: ", ")
          those = those.only { $0.canReview(on: system) }
          guard !those.inOrder.isEmpty else {
            say(
              .failed(
                "one-gate review: nobody reviews the branch \(asked.branch) on \(system.rawValue), asked was \(named), as "
                  + whyNoneReviews(on: system, by: machine.path)
                  + (areBoth
                    ? "; \(onSystem) \(system.other.reviewName) has it reviewed for \(system.other.rawValue) alone"
                    : "")))
            return .noReviewerStarted
          }
          let reviewers = those.inOrder
          try refuseWhatIsMissing(for: reviewers, shown: machine.shown, home: home)
          return try review.had(
            byTheFirstOf: inTheOrderOfABranch(reviewers, commits: count), commits: count,
            reaches: { stage = $0 }, say: say)
        }
        var first: EndOfABranchsReview?
        for system in systems {
          let end = try review(on: system)
          if systems.count > 1 {
            say(
              (end == .reviewed ? Line.passed : Line.failed)(
                "one-gate review: \(what) on \(system.rawValue): \(end.said)"))
          }
          if end != .reviewed, first == nil { first = end }
          if end == .noLongerToBeMade { break }
        }
        return first ?? .reviewed
      })
  } catch let refused as NotItsToReview {
    return ended(.refused, as: refused)
  } catch {
    guard hasAsked else { return ended(.refused, as: error) }
    return ended(EndOfABranchsReview(stage.end(by: error)), as: error)
  }
}

/// The systems for which the range of a branch is reviewed: the one `asked` for, which is refused where the gate does not
/// run on it, or else each whose files it changes, and Linux where it changes none that is reviewed, as a review there notes
/// that. `areBoth` is whether the gate runs on both.
private func systemsOfTheBranch(
  _ named: NamedRange, asked: GateSystem?, in clone: String, say: (Line) -> Void
) throws -> (systems: [GateSystem], areBoth: Bool) {
  let its = try systemsToReview(at: named.tip, in: clone)
  let areBoth = its.systems.count > 1
  if let asked {
    guard its.systems.contains(asked) else {
      throw Refused(
        "\(onSystem) \(asked.reviewName) asks for what the gate of the branch does not have as of \(named.tip.prefix(12)): it "
          + "runs on \(its.systems.map(\.rawValue).joined(separator: " and ")) alone"
          + (its.whyNotDivided.map { ", as far as is known: \($0)" } ?? ""))
    }
    return ([asked], areBoth)
  }
  guard areBoth else { return (its.systems, areBoth) }
  let range = try theWhole(of: named, in: clone)
  let division = try rangeDivision(
    range, notReviewed: RangeNotReviewed(range, of: clone).counting, in: clone)
  let changed = its.systems.filter(division.hasFiles)
  for system in its.systems where !changed.contains(system) {
    say(
      .passed(
        "one-gate review: the branch changes no file that is \(system.rawValue)'s to review"
          + (changed.isEmpty ? "" : ", so it has no review there")))
  }
  return (changed.isEmpty ? [.linux] : changed, areBoth)
}

extension EndOfABranchsReview {
  /// Of a turn whose end says all, without a look at origin.
  fileprivate init(_ end: EndOfATurn) {
    self =
      switch end {
      case .quotaSpent: .quotasSpent
      case .failed: .failed
      case .noEndCame: .noEndCame
      // its line is on origin, and what is left is to read the findings
      case .failedOnceNoted: .pointsNotRead
      case .done, .notNoted, .falseEnd: .notOnOrigin
      case .notBegun, .nothingStarted, .answered: .noReviewerStarted
      }
  }
}

/// A branch while its review is asked for.
private struct ReviewOfABranch {
  let branch: String
  let range: NamedRange
  let system: GateSystem
  let task: Data
  let clone: String
  let repository: String
  let shown: [String]
  let findings: String
  let home: String
  let times: TimesOfARun
  /// The machine's file's reviewers, by the first of which that does not stand by a start is noted where none stands.
  let ofTheFile: [Reviewer]
  /// What each reviewer said of its spent quota, by its name.
  private var saidOfQuotas: [String: String] = [:]

  init(
    branch: String, range: NamedRange, system: GateSystem, task: Data, clone: String,
    repository: String,
    shown: [String], findings: String, home: String, times: TimesOfARun, ofTheFile: [Reviewer]
  ) {
    (self.branch, self.range, self.system, self.task) = (branch, range, system, task)
    (self.clone, self.repository, self.shown) = (clone, repository, shown)
    (self.findings, self.home, self.times, self.ofTheFile) = (findings, home, times, ofTheFile)
  }

  /// The review had by the first of `reviewers` whose quota is not spent.
  mutating func had(
    byTheFirstOf reviewers: [Reviewer], commits: Int, reaches: (StageOfATurn) -> Void,
    say: (Line) -> Void
  ) throws -> EndOfABranchsReview {
    for (index, reviewer) in reviewers.enumerated() {
      if reviewer.rangeCommits < commits {
        say(
          .passed(
            "one-gate review: \(reviewer.name) has \(reviewer.rangeCommits) commits in a range at the most by the machine's "
              + "file, and the branch is given to it whole, with \(commits)"
              + (index == 0 && reviewers.count > 1 ? ", as no reviewer has more" : "")))
      }
      let end = try turn(of: reviewer, reaches: reaches, say: say)
      switch end {
      // of the last, the command could not read the findings of an end that origin has, which are read here
      case nil, .done, .failedOnceNoted:
        return try endOnOrigin(afterAFetch: true, say: say) ?? .notOnOrigin
      case .noEndCame:
        return try endOnOrigin(afterAFetch: true, say: say) ?? .noEndCame
      case .failed:
        _ = tellFindings(ofAReviewWith: nil, say: say)
        return .failed
      case .quotaSpent: break
      case let end?: return EndOfABranchsReview(end)
      }
      if index + 1 < reviewers.count {
        say(
          .passed(
            "one-gate review: \(thatTheQuotaIsSpent(of: reviewer)), so the branch goes on to \(reviewers[index + 1].name)"
          ))
      }
    }
    // none is left: what each said stands together in the last lines, as it may name when its quota is back
    for (index, reviewer) in reviewers.enumerated() {
      say(
        .passed(
          "one-gate review: \(thatTheQuotaIsSpent(of: reviewer))"
            + (index + 1 < reviewers.count
              ? ""
              : ", and no other reviewer is left to ask: run the command again once it is back")))
    }
    return .quotasSpent
  }

  private func thatTheQuotaIsSpent(of reviewer: Reviewer) -> String {
    "\(reviewer.name)'s quota is spent"
      + (saidOfQuotas[reviewer.name].map { ", of which it said: \($0)" }
        ?? ", and when it is back is not known")
  }

  /// How the turn of `reviewer` ended, once its command, where it has one, started something: nil where nothing was left to
  /// review.
  private mutating func turn(
    of reviewer: Reviewer, reaches: (StageOfATurn) -> Void, say: (Line) -> Void
  ) throws -> EndOfATurn? {
    var tries = LinesOfTries()
    var quota: String?
    /// Once a command started nothing: before that every error is whoever's who called.
    var fetches: WaitThroughFetches?
    while true {
      var stage = StageOfATurn.beforeTheReviewer
      func comes(to next: StageOfATurn) {
        stage = next
        reaches(next)
      }
      comes(to: .beforeTheReviewer)
      let why: String
      do {
        let had = try turnHad(
          .branch(range, for: system, task: task, findings: findings), of: clone, by: reviewer,
          among: ofTheFile,
          shown: shown, home: home, times: times, reaches: { comes(to: $0) },
          say: { line in
            // wherever it stands in the line, as the command may begin each with words of its own
            if let words = line.text.range(of: saidOfASpentQuota) {
              quota = String(line.text[words.upperBound...])
            }
            if tries.isNew(line.text) { say(line) }
          })
        guard had?.end == .nothingStarted else {
          if let why = had?.failure { say(.failed("one-gate review: \(why)")) }
          if had?.end == .quotaSpent { saidOfQuotas[reviewer.name] = quota }
          return had?.end
        }
        why = had?.failure ?? ""
        // origin answered
        fetches = WaitThroughFetches(atMost: times.ofFetchesOfNoKnownCause)
      } catch let failed as FetchOfOriginFailed where stage == .beforeTheReviewer {
        try refuseIfInterrupted()
        guard fetches != nil else { throw failed }
        try fetches?.takes(failed, at: .now)
        why = "\(failed)"
      }
      comes(to: .beforeTheReviewer)
      let waits =
        "one-gate review: nothing is started of the branch \(branch) yet, so this command waits and asks \(reviewer.name) "
        + "again each \(times.untilABranchIsAskedAgain) seconds: \(why)"
      if tries.isNew(waits) { say(.passed(waits)) }
      tries.beginAnother()
      let until = ContinuousClock.now + .seconds(times.untilABranchIsAskedAgain)
      while ContinuousClock.now < until {
        try refuseIfInterrupted()
        usleep(100_000)
      }
    }
  }

  /// The end that origin has of the review, by a fetch made for this look where `afterAFetch`, else by the last one: nil where
  /// the review is still to be made.
  func endOnOrigin(afterAFetch: Bool, say: (Line) -> Void) throws -> EndOfABranchsReview? {
    if afterAFetch { try fetchForReviews(clone, say: say) }
    switch try branchNamed(range, in: clone, for: system) {
    case .reviewed(let line):
      say(
        .passed(
          "one-gate review: the branch \(branch) is reviewed\(system.saidBesideLinux), by the line on origin: \(line)"
        )
      )
      return tellFindings(ofAReviewWith: line, say: say) ? .reviewed : .pointsNotRead
    case .noLonger(let why):
      say(.passed("one-gate review: the range \(range.words) is to be made no longer, as \(why)"))
      return .noLongerToBeMade
    case .toBeMade: return nil
    }
  }

  /// Says each finding of the reviews of this very range, of this system's where the line is one system's, by its id, its
  /// title and its file, or that there is none. `line` is that of the finished review, whose count of points the findings
  /// are to bear out: false, and said, where they do not.
  private func tellFindings(ofAReviewWith line: String?, say: (Line) -> Void) -> Bool {
    let found: [Finding]
    let folder: String
    let read = line.flatMap { RangeLine($0) }
    do {
      // a line that names no system is of every file, whichever system its reviewer ran on, and a failed review has no line
      let isOfOne =
        try read.map { $0.system != nil }
        ?? (systemsToReview(at: range.tip, in: clone).systems.count > 1)
      (found, folder) = try withFindings(at: findings, home: home, say: say) { findings in
        let its = try findings.of(repository).filter { finding in
          finding["kind"] == "range"
            && finding["reviewed"].flatMap(NamedRange.init(words:))?.isTheSame(as: range) == true
            && (!isOfOne || finding.systemOfItsReview == system)
        }
        return (its, findings.clone)
      }
    } catch {
      say(
        .failed(
          "one-gate review: the findings of the branch \(branch) are not known here: \(error)\none-gate review findings "
            + "lists them once that is mended"))
      return false
    }
    for finding in found {
      say(
        .passed(
          "one-gate review: \(finding.isOpen ? "" : "closed: ")\(finding.id): \(finding.title) (\(folder)/\(finding.id).md)"
        ))
    }
    if found.contains(where: \.isOpen) {
      say(
        .passed(
          "one-gate review: weigh each and close it, several of one outcome by one call, by \(closingCommands("<id>"))"
        ))
    }
    guard let read, case .points(let count) = read.end else {
      return true
    }
    let itsOwn = found.count { $0["reviewer"] == read.reviewer && $0[minutesOfTheBound] == nil }
    guard itsOwn >= count else {
      say(
        .failed(
          "one-gate review: the line of \(read.reviewer) counts \(count) points, and \(findings) holds \(itsOwn) of them: "
            + "look at whether the machine that made the review has the same \"findings\" in its file"
        ))
      return false
    }
    if found.isEmpty {
      say(.passed("one-gate review: the review raised no point, so there is no finding"))
    }
    return true
  }
}

extension Line {
  fileprivate var text: String {
    switch self {
    case .passed(let text), .failed(let text): text
    }
  }
}

/// Refuses the name of a reviewer that the machine's file does not give, before anything is asked of origin.
private func refuseAnUnknownReviewer(
  _ name: String?, among given: [Reviewer], of machine: ReviewMachineFile
) throws {
  guard let name, !given.contains(where: { $0.name == name }) else { return }
  throw ReviewersAsked.unknown(name, among: given, of: machine)
}
