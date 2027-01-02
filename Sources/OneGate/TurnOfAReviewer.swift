import Foundation

/// What a reviewer is asked to review of a clone, of which the review itself is looked for once its lock is held.
enum TurnAsked {
  case plan(PlanToReview, PlanAsked)
  /// `findings` is their address. Where it `startsAReviewer` not, a range that asks nobody anything is taken alone.
  case range(RangeAsked, for: GateSystem, findings: String, startsAReviewer: Bool)
  /// A part is read whole by one review, on macOS where the repository's gate runs there alone (`SystemsToReview.ofTheParts`).
  case part(PartsAsked, for: GateSystem, findings: String)
  /// The range of a branch before it lands, with the task that it was written for.
  case branch(NamedRange, for: GateSystem, task: Data, findings: String)

  /// The system whose machine has the review made. That of a plan is Linux's, as of documents that no gate builds.
  var system: GateSystem {
    switch self {
    case .plan: .linux
    case .range(_, let system, _, _), .part(_, let system, _), .branch(_, let system, _, _): system
    }
  }
}

/// How a turn ended that a reviewer had.
struct TurnHad {
  let end: EndOfATurn
  /// Why it failed, or gave no end, for whoever asked for it to say: nil for every other end.
  var failure: String?
}

/// What the command of an entry's `given-to` has beside the bound of the review it is given, in seconds: for its way to the
/// machine that makes the review, a clone and the fetches there, the start of a sandbox, and the pushes of the findings and the
/// note once the reviewer has ended, each of which has `networkBound` by itself. A wait for a free place there is not in it.
let timeAroundAGivenReview = 30 * 60

/// The one place where a turn of `reviewer` is had: made here by its agent, or given to its command, for every command that
/// has a review made. `all` are the machine's file's reviewers, in their order: by the first of them that does not stand by a
/// start is noted where none stands on the default branch (`noteAStartWhereNoneStands`), and a path that a range opened is said
/// to be due to those that do not (`sayWhatIsToBeRead`). nil, and said, where nothing is left of what is `asked` for. An error is
/// thrown, and how far the turn came by then is told to `reaches`. A range that asks nobody anything is noted here, by no command.
func turnHad(
  _ asked: TurnAsked, of clone: String, by reviewer: Reviewer, among all: [Reviewer],
  shown: [String],
  home: String, times: TimesOfARun = TimesOfARun(), reaches: (StageOfATurn) -> Void = { _ in },
  say: (Line) -> Void
) throws -> TurnHad? {
  let system = asked.system
  func range(_ range: RangeAsked, as agent: Agent?, findings: String) throws -> TurnHad? {
    let turn = try reviewRange(
      of: clone, by: reviewer, among: all, as: agent, shown: shown, findings: findings, home: home,
      range, for: system,
      bound: times.ofARange, reaches: reaches, say: say)
    return turn.map { TurnHad(end: $0.end, failure: refusal(ofAFailureOf: $0)) }
  }
  switch (reviewer.madeBy, asked) {
  case (_, .range(let next, _, let findings, startsAReviewer: false)):
    return try range(next, as: nil, findings: findings)
  case (.agent(let agent), .range(let next, _, let findings, startsAReviewer: true)):
    return try range(next, as: agent, findings: findings)
  case (.agent(let agent), .plan(let plan, let how)):
    let answer = try answerOnAPlan(
      plan, by: reviewer, as: agent, shown: shown, home: home, how, bound: times.ofAPlan,
      reaches: reaches, say: say)
    guard let answer else { return nil }
    // of one that others may be asked for too it is said as it is noted, once none is left to ask
    if case .failed(_, let told) = answer, how == .alone {
      return TurnHad(end: .failed, failure: refusal(ofAFailedPlan: told))
    }
    return TurnHad(end: .answered(answer))
  case (.agent(let agent), .part(let part, _, let findings)):
    let turn = try readNextPart(
      of: clone, by: reviewer, as: agent, shown: shown, findings: findings, home: home, part,
      for: system,
      bound: times.ofARange, reaches: reaches, say: say)
    return turn.map { TurnHad(end: $0.endOfTheTurn, failure: refusal(ofAFailureOf: $0)) }
  case (.agent(let agent), .branch(let range, _, let task, let findings)):
    return try reviewBranch(
      range, for: system, of: clone, by: reviewer, as: agent, task: task, shown: shown,
      findings: findings,
      home: home, among: all, bound: times.ofARange, reaches: reaches, say: say)
  case (.command(let command), _):
    let repository = try reviewedName(of: clone)
    var notedHere: (range: RangeAsked, findings: String)?
    var turn = ReviewsInTurn.rangesAndParts(system)
    var task: Data?
    switch asked {
    case .plan(let plan, _): turn = .plan(commit: plan.commit)
    case .branch(let range, _, let its, _):
      turn = .branch(commit: range.tip, reviewer: reviewer.name, system: system)
      task = its
    case .range, .part: break
    }
    let had = try inTurn(turn, of: repository, home: home, say: say) { () -> TurnHad? in
      switch try asked.reviewToGive(of: clone, by: reviewer, say: say) {
      case .named(let named):
        let before = Set(try linesNoted(in: clone))
        let had = try givenOut(
          named, task, to: command, of: repository, on: system, in: clone, times: times,
          reaches: reaches,
          say: say)
        guard had.end.saysThatItIsNoted else { return had }
        // whose failure origin is told nothing of
        if case .branch = asked, had.end == .failed { return had }
        if case .plan(let plan, _) = asked {
          // until origin has said it, whose review it was that ended is not known
          reaches(.writing(isOfAReviewer: true))
          let stands = try answerThatStands(on: plan, for: reviewer.name) { _ in }
          if stands != nil { reaches(.noted) }
          switch stands {
          case .unfinishedAndNoted where had.end != .failed:
            say(
              .passed(
                "one-gate review: origin has a line of \(reviewer.name) that its review of the plan did not finish, and "
                  + "none that finished it, so the plan waits for the other reviewers"))
            return TurnHad(end: .answered(.unfinishedAndNoted))
          case .some: return had
          case nil: break
          }
        } else {
          // until origin has said it, the end is not known to be there
          reaches(.writing(isOfAReviewer: true))
          guard try asked.isStillDue(named, in: clone, by: reviewer, since: before) else {
            reaches(.noted)
            return had
          }
        }
        return TurnHad(
          end: .falseEnd,
          failure:
            "the \(named.said) was given to \(OneGate.named(command)), which ended as where origin has the end of "
            + "that review, and origin has none: look at whether the command ends with the exit status of the one-gate it "
            + "runs, and whether the two machines have one origin")
      case .asksNobody(let next, let findings): notedHere = (next, findings)
      case .answered(let answer): return TurnHad(end: .answered(answer))
      case .none: break
      }
      return nil
    }
    // out of that lock, which this takes itself
    guard let notedHere else { return had }
    return try range(notedHere.range, as: nil, findings: notedHere.findings)
  }
}

/// What there is to give to a command of what is asked for.
private enum ReviewToGive {
  case named(NamedReview)
  /// A range that is noted here.
  case asksNobody(RangeAsked, findings: String)
  /// A plan of which a line of the reviewer says already that its review did not finish, which is said.
  case answered(AnswerOnAPlan)
  /// Nothing, which is said.
  case none
}

extension TurnAsked {
  /// The review by its name, looked for in origin as it is now, as the one that is made here is once its lock is held.
  fileprivate func reviewToGive(
    of clone: String, by reviewer: Reviewer, say: (Line) -> Void
  ) throws -> ReviewToGive {
    /// A command that is told of no system has one on the other side that may know none either, so it is given the words it was
    /// always given, which mean Linux there.
    func named(_ kind: NamedReview.Kind) -> ReviewToGive {
      switch kind {
      case .range, .branch:
        .named(
          NamedReview(
            reviewer: reviewer.name, kind: kind, system: reviewer.givesSystem ? system : nil))
      case .plan, .part: .named(NamedReview(reviewer: reviewer.name, kind: kind))
      }
    }
    switch self {
    case .plan(let plan, let how):
      if how != .now, let stands = try answerThatStands(on: plan, for: reviewer.name, say: say) {
        return stands == .finished ? .none : .answered(stands)
      }
      return named(.plan(commit: plan.commit))
    // asked for by one-gate review one alone, which gives none out
    case .range(.named(let range), _, _, _): return named(.range(range))
    case .range(.next(let dueAt), _, let findings, _):
      try fetchForReviews(clone, say: say)
      let next = try nextRange(of: clone, by: reviewer, for: system, dueAt: dueAt, say: say)
      guard let next else { return .none }
      if try asksNobody(next, of: clone, for: system) {
        return .asksNobody(.next(dueAt: dueAt), findings: findings)
      }
      return named(.range(NamedRange(excluded: next.excluded, tip: next.tip)))
    case .branch(let range, _, _, _):
      try fetchForReviews(clone, say: say)
      switch try branchNamed(range, in: clone, for: system) {
      case .toBeMade: return named(.branch(range))
      case .reviewed(let line):
        let when = try notedAt(line, in: clone)
        say(
          .passed(
            "one-gate review: the range \(range.words) of a branch is reviewed already: \(line)\(when)"
          ))
      case .noLonger(let why):
        say(
          .passed(
            "one-gate review: the range \(range.words) of a branch is to be made no longer, as \(why)"
          ))
      }
      return .none
    case .part(let asked, _, _):
      try fetchForReviews(clone, say: say)
      let reads = try pathsBeingRead(in: clone).reads
      guard let (read, part) = partDueLongest(reads, asked, for: reviewer) else {
        sayNoPart(
          of: clone, as: try whyNoTurn(reads, asked, for: reviewer.name, in: clone), say: say)
        return .none
      }
      return named(.part(NamedPart(path: read.path, commit: read.commit, part: part.part)))
    }
  }
}

extension TurnAsked {
  /// Whether origin, asked now, has no end of the range or the part `named`, so that the next look would find it due and give it
  /// out again at once. `before` are all the lines as it was given out.
  fileprivate func isStillDue(
    _ named: NamedReview, in clone: String, by reviewer: Reviewer, since before: Set<String>
  ) throws -> Bool {
    switch named.kind {
    case .plan: return false
    case .range(let range):
      try fetchForReviews(clone) { _ in }
      // by its own line, as after an end at the bound a smaller range that begins where it did is due at once, and as the
      // machine that was named it judges it, which makes none that is to be cut smaller by now
      guard case .toBeMade = try rangeNamed(range, in: clone, by: reviewer.name, for: system)
      else {
        return false
      }
      return try whyNoLongerWritten(
        range, in: clone, by: reviewer.name, since: before, for: system) == nil
    case .branch(let range):
      try fetchForReviews(clone) { _ in }
      if case .toBeMade = try branchNamed(range, in: clone, for: system) { return true }
      return false
    case .part(let part):
      try fetchForReviews(clone) { _ in }
      let reads = try pathsBeingRead(in: clone).reads
      // as a range is judged: open by its name, whatever its time, as by hand one is given out due or not, and with no
      // line of it since it was given out
      guard partDueLongest(reads, .named(part), for: reviewer) != nil else { return false }
      return try !linesNoted(in: clone).contains {
        !before.contains($0) && PartLine($0).map(part.isOf) == true
      }
    }
  }
}

extension EndOfATurn {
  /// Of one that was given to a command: whether the command's word is that origin has its end.
  fileprivate var saysThatItIsNoted: Bool {
    switch self {
    case .done, .failed, .failedOnceNoted: true
    case .quotaSpent, .notBegun, .notNoted, .answered, .nothingStarted, .noEndCame, .falseEnd:
      false
    }
  }
}

/// How the command that a review was given to ended, by its exit status.
enum EndOfAGivenReview: Equatable {
  /// The status of the `one-gate review one` that it had make the review, which it ends with.
  case ofTheReview(EndOfOneReview)
  /// The command's own word that it had none made.
  case ofTheCommand(EndOfTheCommand)
  /// The review was ended where it was made, by the signal of that number.
  case endedThere(by: Int32)
  case failed(End)

  init(_ end: End) {
    self = .failed(end)
    switch end {
    case .stoppedByThisProcess: self = .ofTheCommand(.noEndCame)
    case .exited(let status):
      if let its = EndOfOneReview.allCases.first(where: { $0.status == status }) {
        self = .ofTheReview(its)
      } else if let own = EndOfTheCommand.allCases.first(where: { $0.status == status }) {
        self = .ofTheCommand(own)
      } else if (129...192).contains(status) {
        self = .endedThere(by: status - 128)
      }
    case .signaled: break
    }
  }

  /// What the turn comes to by it, where origin bears that out (`turnHad`). A failure and a spent quota of a plan are as those
  /// of a range: the first is noted on origin, and the second is this one's to note once no other is left to ask.
  ///
  /// By a signal there, and by a status that nobody gave a meaning, as ssh's 255 after an hour, a reviewer may have been
  /// started, and its end may be on origin. A daily review is given out again an hour later all the same, by what origin has
  /// then. Whoever waits for the review of a branch is told that its end did not come, and not that nobody was started.
  func ofTheTurn(of kind: NamedReview.Kind) -> EndOfATurn {
    switch self {
    case .ofTheReview(.reviewed), .ofTheReview(.noLongerToBeMade): .done
    case .ofTheReview(.quotaSpent): .quotaSpent
    case .ofTheReview(.failed): .failed
    case .ofTheReview(.notToldAll): .failedOnceNoted
    case .ofTheReview(.notOnOrigin): .notNoted
    case .ofTheReview(.noReviewerStarted), .ofTheReview(.refused): .notBegun
    case .endedThere, .failed: if case .branch = kind { .noEndCame } else { .notBegun }
    case .ofTheCommand(.nothingStarted): .nothingStarted
    case .ofTheCommand(.noEndCame): .noEndCame
    }
  }

  fileprivate var said: String {
    switch self {
    case .ofTheReview(let end): end.said
    case .ofTheCommand(let end): end.said
    case .endedThere(let signal): "the signal \(signal) ended the review where it was made"
    case .failed:
      "the command failed, by no status that it is to end with, and whether a reviewer was started is not known"
    }
  }
}

/// What a command that is given reviews says by a status of its own, where it has none of a review to end with.
enum EndOfTheCommand: CaseIterable {
  case nothingStarted
  case noEndCame

  var status: Int32 {
    switch self {
    case .nothingStarted: nothingWasSent
    case .noEndCame: 5
    }
  }

  /// As the last line says it, and README's table.
  var said: String {
    switch self {
    case .nothingStarted: "the command had no review started, as no machine could take it now"
    case .noEndCame:
      "the review was started, or may have been, and its end did not come back: it may go on where it is made"
    }
  }
}

/// The review `named` given to `command`, in the folder of the clone, with the `task` of a branch as its standard input, and
/// its end waited for. Each line that the command prints
/// is said as it comes. After a signal the command has as long to end as a gate has, as it may be the review itself, and what may
/// go on elsewhere is told for the signal's last line.
private func givenOut(
  _ named: NamedReview, _ task: Data?, to command: [String], of repository: String,
  on system: GateSystem, in clone: String,
  times: TimesOfARun, reaches: (StageOfATurn) -> Void, say: (Line) -> Void
) throws -> TurnHad {
  let began = ContinuousClock.now
  let command = command.map { word in
    switch word {
    case "{repository}": repository
    case Reviewer.systemWord: system.reviewName
    default: word
    }
  }
  let its = "\(named.said), given to \(OneGate.named(command))"
  let isAPlan = if case .plan = named.kind { true } else { false }
  let bound = (isAPlan ? times.ofAPlan : times.ofARange) + times.aroundAGivenReview
  say(.passed("\(reviewLineBegins)\(its), for \(bound / 60) minutes at most"))
  var hasBegun = false
  var last = ""
  let end: End
  do {
    end = try inFolder { folder in
      var input = "/dev/null"
      if let task {
        input = "\(folder)/\(taskOfTheRange)"
        try task.write(to: URL(fileURLWithPath: input))
      }
      return try passingOn(
        whatIsPrintedBy: command + named.words, in: clone, input: input,
        stoppingAfter: .seconds(bound),
        endingWithin: timeAGateHasToEnd,
        begun: {
          hasBegun = true
          reaches(.withACommand)
        },
        take: { line in
          if !line.allSatisfy(\.isWhitespace) { last = line }
          say(.passed(line.hasPrefix(reviewLineBegins) ? line : reviewLineBegins + line))
        })
    }
  } catch {
    guard hasBegun else { throw error }
    if interruptingSignal != nil {
      tellOfTheEnd(left: "\(its), which may go on where that has it made")
      throw error
    }
    return TurnHad(
      end: .noEndCame,
      failure: "\(its): its end is not known, and it may go on where that has it made: \(error)")
  }
  let ended = EndOfAGivenReview(end)
  let told = "\(its), ended with \(end.whatHappened): \(ended.said) (\(seconds(since: began))s)"
  let turn = ended.ofTheTurn(of: named.kind)
  switch turn {
  case .done, .quotaSpent, .answered:
    say(.passed("\(reviewLineBegins)\(told)"))
    return TurnHad(end: turn)
  case .failed, .failedOnceNoted, .notBegun, .notNoted, .nothingStarted, .noEndCame, .falseEnd:
    let words =
      last.isEmpty
      ? "it printed nothing"
      : "its last line was: \(cutWithoutKeys(last, to: .firstCharacters(400)).text)"
    return TurnHad(end: turn, failure: "\(told); \(words)")
  }
}
