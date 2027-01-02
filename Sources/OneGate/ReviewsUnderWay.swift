import Foundation

/// A reviewer and a repository, by their names, as the lines of a review name it.
struct ReviewerOfARepository: Hashable, Sendable {
  let reviewer: String
  let repository: String
}

/// The reviews of a repository that are made on one system: those of the other are held up by none of them.
private struct RepositoryOnASystem: Hashable {
  let repository: String
  let system: GateSystem
}

/// A reviewer, by its name, and the system for which it would have a range.
struct RangeKey: Hashable, Sendable {
  let reviewer: String
  let system: GateSystem
}

/// What a look at one clone found that waits there, for whichever reviewer can have it.
struct WhatWaits: Equatable, Sendable {
  let clone: String
  let repository: String
  /// Whether the look could tell what waits: else the rest is empty for that alone.
  var isKnown = true
  /// nil where no commit waits.
  var behind: CommitsBehind?
  /// The parts of paths that are read whole and are open, those that wait for someone to ask too.
  var openParts = 0
  /// How many of those are of the repository's baseline, by the name of the reviewer who alone reads them.
  var openOfABaseline: [String: Int] = [:]
  /// Its plans that nobody has finished a review of.
  var plans: [PlanThatWaits] = []
  /// The next range of each system as each reviewer that can review there would have it.
  var ranges: [RangeKey: RangeThatWaits] = [:]
  /// When the part of a path that is due longest is due for each reviewer, by its name: none where none is that has a turn
  /// before someone asks.
  var partsDue: [String: Date] = [:]
  /// The system on which those parts are read.
  var systemOfTheParts = GateSystem.linux
}

extension WhatWaits {
  /// Without what waits for each of `reviewers`, but a range that asks nobody anything, which starts none of them.
  func without(_ reviewers: Set<String>) -> WhatWaits {
    var left = self
    left.plans = plans.map { plan in
      PlanThatWaits(commit: plan.commit, by: plan.by.filter { !reviewers.contains($0) })
    }
    left.ranges = ranges.filter {
      !reviewers.contains($0.key.reviewer) || $0.value.startsNoReviewer
    }
    left.partsDue = partsDue.filter { !reviewers.contains($0.key) }
    return left
  }

  /// How many plans there are that some reviewer may have at `now`, and of how many systems there is a range, and whether
  /// there is a part, 1 for one.
  func kindsDue(at now: Date) -> [Int] {
    [
      plans.count { !$0.by.isEmpty },
      Set(ranges.filter { $0.value.due <= now }.map(\.key.system)).count,
      partsDue.values.contains { $0 <= now } ? 1 : 0,
    ]
  }
}

/// A plan that waits for its review.
struct PlanThatWaits: Equatable, Sendable {
  let commit: String
  /// The reviewers that have no line of a review of it.
  let by: [String]
}

/// The range of a clone that waits, as one reviewer would have it, and what of the look at it decides when it has its turn.
struct RangeThatWaits: Equatable, Sendable {
  let due: Date
  /// Whether nothing of it is asked of a reviewer, so that its turn takes no place. Looked at once it is due.
  let startsNoReviewer: Bool
  /// Whether the reviewer failed on its last commit already, so that it is due for it a day after that alone.
  var hasFailed = false
}

/// How many reviews of ranges and plans a reviewer has under way at the most, by the machine's file.
struct PlacesOfAReviewer: Equatable, Sendable {
  let reviewer: String
  let atOnce: Int
}

/// One review that a run of `one-gate review waiting` begins, on a thread of its own.
struct ReviewTurn: Equatable, Sendable {
  enum Kind: Equatable, Sendable {
    case plan(commit: String)
    case range(GateSystem)
    /// A range that is noted and asked of nobody, which takes no place.
    case rangeOfNoReviewer(GateSystem)
    /// The part of a path due longest.
    case part(GateSystem)
  }
  let clone: String
  let pair: ReviewerOfARepository
  let kind: Kind

  var takesAPlace: Bool { if case .rangeOfNoReviewer = kind { false } else { true } }

  /// The system for which it is made: a plan's is Linux, as it is of documents.
  var system: GateSystem {
    switch kind {
    case .plan: .linux
    case .range(let system), .rangeOfNoReviewer(let system), .part(let system): system
    }
  }

  /// The commit of the plan that it reviews, nil for a range and a part.
  var plan: String? { if case .plan(let commit) = kind { commit } else { nil } }
}

/// How a turn ended, as its thread sends it to the thread that runs the command.
enum EndOfATurn: Equatable, Sendable {
  /// Its end is on origin, or nothing was left to review.
  case done
  /// The review failed, which is noted: it is due again a day later.
  case failed
  case quotaSpent
  /// Nothing was read: an error came before a reviewer was started, as of a fetch that met no origin, or the one that was
  /// started says that it is not signed in (`NotSignedIn`).
  case notBegun
  /// The review was made and its end is not on origin, so it would be due at once again.
  case notNoted
  /// Of a plan's review, whose failure or spent quota is noted once no reviewer is left to ask, unless its line stands.
  case answered(AnswerOnAPlan)
  /// Its end is on origin, and something failed after that, as the telling of a plan's points.
  case failedOnceNoted
  /// The command that the review was given to started nothing: it is no failure of the run and no answer, and says nothing of a
  /// quota.
  case nothingStarted
  /// Its end did not come here from that command, and the review may go on: alike.
  case noEndCame
  /// The command that the review was given to ended as where origin has its end, and origin has none.
  case falseEnd

  /// What it is of a plan's review, nil where it answers nothing.
  var answerOnAPlan: AnswerOnAPlan? {
    switch self {
    case .answered(let answer): answer
    case .done, .failedOnceNoted: .finished
    // the command had it noted where the review was made
    case .failed: .unfinishedAndNoted
    case .quotaSpent: .quotaSpent
    case .notBegun, .notNoted, .falseEnd: .notNoted
    case .nothingStarted, .noEndCame: nil
    }
  }
}

/// How far a turn came, told by what makes it as it comes there, by which an error that ends it is known for one that cost no
/// review, one that lost the end of a review, or one that lost nothing.
enum StageOfATurn: Equatable, Sendable {
  case beforeTheReviewer
  /// A command that the review was given to has begun, and its end has not come.
  case withACommand
  /// Its reviewer is started, or has ended.
  case reviewing
  /// What came of it, points or an end, is being written on origin, which may have it or not. `isOfAReviewer` is false where
  /// none was started, as of a range that asks nobody anything or of findings that stood with no note.
  case writing(isOfAReviewer: Bool)
  /// Its end is on origin.
  case noted

  /// The stage as what came of the turn is written.
  var asItWrites: StageOfATurn {
    switch self {
    case .beforeTheReviewer: .writing(isOfAReviewer: false)
    case .withACommand, .reviewing: .writing(isOfAReviewer: true)
    case .writing, .noted: self
    }
  }

  /// How a turn ended that `error` ended here.
  func end(by error: any Error) -> EndOfATurn {
    if error is NotSignedIn { return .notBegun }
    return switch self {
    case .beforeTheReviewer, .writing(isOfAReviewer: false): .notBegun
    case .withACommand: .noEndCame
    case .reviewing, .writing(isOfAReviewer: true): .notNoted
    case .noted: .failedOnceNoted
    }
  }
}

/// How long a reviewer begins nothing once its quota was found spent, in seconds: a review that is tried costs a sandbox and a
/// copy of the repository for a refusal that comes in seconds, and most quotas are given back after hours, so that an hour
/// is little of what is waited anyway and leaves most of a place unused where the quota is back at once.
let quotaRest: TimeInterval = 60 * 60

/// How long a run leaves alone what an error ended, in seconds, which a test makes small. A run goes on for days, so what
/// it left to the next one would wait for days.
struct RestsAfterAnError: Equatable, Sendable {
  /// Where no reviewer was started, or one that is not signed in: such an error, as of a network that was gone, is over soon and cost seconds, and each
  /// try that meets it again says it again, so that an hour, as after a spent quota, is little beside the day a range waits.
  var ofNoReview: TimeInterval = 60 * 60
  /// Where the review was made and its end is not on origin, or a command said that it is there and it is not: it is made anew,
  /// which costs a whole review, so it waits as long as one that failed.
  var ofALostEnd = rangeWait
  /// Where the command that a review was given to started nothing, or its end did not come (`EndOfATurn.noEndCame`): so that
  /// the command is not asked without a pause.
  var ofNoEnd = TimeInterval(lookAgainAfter)
  /// Where a reviewer's quota was found spent, for that reviewer.
  var ofASpentQuota = quotaRest
}

/// What a run leaves alone for a while: once its time has come it is begun again.
struct LeftAlone: Hashable, Sendable {
  enum What: Hashable, Sendable {
    /// The plans, and the ranges and the parts of Linux.
    case everythingOnLinux
    case rangesAndParts(GateSystem)
    case plan(String)
  }
  let repository: String
  /// nil where it is left alone by each, as a review of it may stand or go on that nobody here knows the end of.
  let reviewer: String?
  let what: What
}

/// How long one is left alone, by whose review and why.
struct Pause: Equatable, Codable, Sendable {
  enum Cause: String, Codable, Sendable {
    /// An error ended the review.
    case anError = "an error"
    /// Its command started nothing.
    case nothingStarted = "nothing started"
    /// Its command gave no end of it, and it may go on.
    case noEndCame = "no end came"
    /// Its command gave a false one (`EndOfATurn.falseEnd`).
    case falseEnd = "a false end"

    /// Whether the next run knows of it too (`PausesOfARepository`). The others have nothing go on anywhere, and are over as
    /// soon as what was amiss is mended, which a new run may find.
    var outlastsTheRun: Bool {
      switch self {
      case .anError, .nothingStarted: false
      case .noEndCame, .falseEnd: true
      }
    }
  }
  let until: Date
  let by: String
  let cause: Cause
}

extension Date {
  /// Itself, or the first whole second after it, as a file of `PausesOfARepository` has no fraction of one.
  fileprivate var toTheNextSecond: Date {
    Date(timeIntervalSince1970: timeIntervalSince1970.rounded(.up))
  }
}

/// A plan that a run has given to a reviewer, whose failure or spent quota is noted once a review of it finished or no other
/// is left to ask (`reviewPlan`).
struct PlanOfARun: Equatable, Sendable {
  let clone: String
  let repository: String
  let commit: String
  /// The reviewers that had no line of a review of it on origin at the last look.
  var asked: [String]
  /// The last of each, `notNoted` where an error left it on origin in no note.
  var answers: [String: AnswerOnAPlan] = [:]
  /// The reviewers whose command gave no end of its review, which may go on: what they did is known to nobody, so that
  /// each is waited for, whatever else ends.
  var ofNoEnd: Set<String> = []
  /// The reviewers whose answer was noted with all that there were.
  var noted: Set<String> = []

  /// Whether nobody is to read it any more. What did not finish is the answer of its reviewer alone.
  var isFinished: Bool { answers.values.contains(.finished) }

  /// The answers that say a review did not finish, and that nothing on origin says yet.
  var leftToNote: [String: AnswerOnAPlan] {
    answers.filter { !noted.contains($0.key) && $0.value.isToBeNoted }
  }
}

/// What a run of `one-gate review waiting` has under way, and what it knows by the ends that came: owned by the thread that
/// runs the command, and a value, so that what begins next is a function of it, of what waits, the places and the time.
struct ReviewsUnderWay: Equatable {
  private(set) var turns: [ReviewTurn] = []
  /// The reviewers whose quota was found spent, by when each is tried again: with one review alone, whose end says whether the
  /// quota is back.
  private(set) var resting: [String: Date] = [:]
  private var trials: [String: ReviewTurn] = [:]
  private let rests: RestsAfterAnError
  /// What is left alone whose end is on origin nowhere: it would be begun at each look else.
  private var pauses: [LeftAlone: Pause] = [:]
  /// Those whose command gave no end, or a false one, of the last review it was given there for the system: they come after
  /// the others where one can have what they were given, or a command that never answers would be asked first for ever.
  private var comesLast: [GateSystem: Set<ReviewerOfARepository>] = [:]
  /// The repositories of which this run knows what the runs before it kept.
  private var known: Set<String> = []
  private(set) var plans: [PlanOfARun] = []

  init(rests: RestsAfterAnError = RestsAfterAnError()) { self.rests = rests }

  /// Takes what the runs before kept of `repository`, the first time that this run meets it: from then on it knows more itself.
  mutating func take(_ kept: PausesOfARepository, of repository: String) {
    guard known.insert(repository).inserted else { return }
    for one in kept.pauses {
      let left = LeftAlone(
        repository: repository, reviewer: one.isForAll ? nil : one.pause.by, what: one.what)
      pauses[left] = one.pause
    }
    for (system, names) in [(GateSystem.linux, kept.last), (.macOS, kept.lastOnMacOS ?? [])] {
      for name in names {
        comesLast[system, default: []].insert(
          ReviewerOfARepository(reviewer: name, repository: repository))
      }
    }
  }

  /// What the next run is to know of `repository`. One that is not among `reviewers`, as the machine's file gives it no more,
  /// comes after nobody.
  func toKeep(of repository: String, among reviewers: [String], at now: Date)
    -> PausesOfARepository
  {
    let kept = pauses.filter {
      $0.key.repository == repository && $0.value.cause.outlastsTheRun && $0.value.until > now
    }
    func last(on system: GateSystem) -> [String] {
      comesLast[system, default: []]
        .filter { $0.repository == repository && reviewers.contains($0.reviewer) }
        .map(\.reviewer).sorted()
    }
    return PausesOfARepository(
      pauses: kept.map { left, pause in
        PausesOfARepository.Kept(
          what: left.what, isForAll: left.reviewer == nil,
          pause: Pause(until: pause.until.toTheNextSecond, by: pause.by, cause: pause.cause))
      }.sorted {
        ($0.what.written, $0.pause.by, $0.isForAll ? 1 : 0)
          < ($1.what.written, $1.pause.by, $1.isForAll ? 1 : 0)
      },
      last: last(on: .linux), lastOnMacOS: last(on: .macOS))
  }

  func placesTaken(by reviewer: String) -> Int {
    turns.count { $0.pair.reviewer == reviewer && $0.takesAPlace }
  }

  /// What begins now: the plans first, as a plan holds work back, then the ranges that are due, the one due longest first,
  /// then the parts of paths, alike. Each goes to the first of `places`, in the order of `inOrder`, that has a free place,
  /// whose quota is not spent and which may have it, so that one that cannot holds back nothing that another can. A plan has
  /// one reader at a time and waits for no range; of the ranges and parts of a repository there is one review at a time for
  /// each system, whoever makes it. A part leaves a range its turn that is due and waits for a place alone. A range that
  /// asks nothing of a reviewer begins whether a place is free or not. A reviewer whose quota is spent begins nothing until
  /// it is tried again, and then one review alone, until that has ended.
  func whatBegins(of waiting: [WhatWaits], places: [PlacesOfAReviewer], at now: Date)
    -> [ReviewTurn]
  {
    var begun: [ReviewTurn] = []
    var free: [String: Int] = [:]
    for (reviewer, atOnce) in places.map({ ($0.reviewer, $0.atOnce) })
    where mayBegin(reviewer, at: now) {
      let left = atOnce - placesTaken(by: reviewer)
      free[reviewer] = resting[reviewer] == nil ? left : min(left, 1)
    }
    let names = places.map(\.reviewer)
    func begin(_ kind: ReviewTurn.Kind, of one: WhatWaits, by reviewer: String) {
      let turn = ReviewTurn(
        clone: one.clone,
        pair: ReviewerOfARepository(reviewer: reviewer, repository: one.repository), kind: kind)
      if turn.takesAPlace { free[reviewer, default: 0] -= 1 }
      begun.append(turn)
    }
    func hasAPlace(_ reviewer: String) -> Bool { free[reviewer, default: 0] > 0 }
    for one in waiting {
      for plan in one.plans
      where !(turns + begun).contains(where: { $0.clone == one.clone && $0.plan == plan.commit }) {
        let reader = inOrder(names, for: one, on: .linux).first {
          hasAPlace($0) && plan.by.contains($0) && mayRead(plan.commit, of: one, by: $0, at: now)
        }
        if let reader { begin(.plan(commit: plan.commit), of: one, by: reader) }
      }
    }
    var busy = Set(
      turns.filter { $0.plan == nil }.map {
        RepositoryOnASystem(repository: $0.pair.repository, system: $0.system)
      })
    let longestFirst = waiting.flatMap { one in
      GateSystem.allCases.compactMap { system in
        let due = rangesDue(of: one, on: system, for: names, at: now)
        return due.map(\.range.due).min().map {
          (
            one: one, its: RepositoryOnASystem(repository: one.repository, system: system),
            ranges: due, since: $0
          )
        }
      }
    }.sorted { $0.since < $1.since }
    for (one, its, ranges, _) in longestFirst where !busy.contains(its) {
      guard let next = ranges.first(where: { $0.range.startsNoReviewer || hasAPlace($0.reviewer) })
      else { continue }
      busy.insert(its)
      begin(
        next.range.startsNoReviewer ? .rangeOfNoReviewer(its.system) : .range(its.system), of: one,
        by: next.reviewer)
    }
    for (_, its, ranges, _) in longestFirst
    where ranges.contains(where: { mayBegin($0.reviewer, at: now) }) {
      busy.insert(its)
    }
    let parts = waiting.compactMap { one in
      let system = one.systemOfTheParts
      let due = inOrder(names, for: one, on: system).compactMap { name in
        one.partsDue[name].map { (reviewer: name, due: $0) }
      }
      .filter {
        $0.due <= now && !isLeftAlone(.rangesAndParts(system), of: one, by: $0.reviewer, at: now)
      }
      return due.map(\.due).min().map { (one: one, by: due.map(\.reviewer), since: $0) }
    }.sorted { $0.since < $1.since }
    for (one, by, _) in parts {
      let its = RepositoryOnASystem(repository: one.repository, system: one.systemOfTheParts)
      guard !busy.contains(its), let reader = by.first(where: hasAPlace) else { continue }
      busy.insert(its)
      begin(.part(its.system), of: one, by: reader)
    }
    return begun
  }

  /// `reviewers` in the order of the machine's file, those last whose command gave no end of what it had there for
  /// `system`, or a false one.
  private func inOrder(_ reviewers: [String], for one: WhatWaits, on system: GateSystem) -> [String]
  {
    func isLast(_ name: String) -> Bool {
      comesLast[system, default: []].contains(
        ReviewerOfARepository(reviewer: name, repository: one.repository))
    }
    return reviewers.filter { !isLast($0) } + reviewers.filter(isLast)
  }

  /// The ranges of a clone on `system` that are due for those of `reviewers` that may have them, in their order, a place or
  /// not.
  private func rangesDue(
    of one: WhatWaits, on system: GateSystem, for reviewers: [String], at now: Date
  ) -> [(reviewer: String, range: RangeThatWaits)] {
    inOrder(reviewers, for: one, on: system).compactMap { name in
      one.ranges[RangeKey(reviewer: name, system: system)].map { (reviewer: name, range: $0) }
    }
    .filter {
      $0.range.due <= now
        && !isLeftAlone(.rangesAndParts(system), of: one, by: $0.reviewer, at: now)
    }
  }

  /// How far the reviews are behind, in the words a reader looks for by `is behind by`: every commit that waits counts, due or
  /// not, in a review under way or not. Then what holds the repositories up, and each reviewer's places and what holds it up,
  /// where anything does.
  func howFarBehind(_ places: [PlacesOfAReviewer], waiting: [WhatWaits], at now: Date) -> String {
    let behind = waiting.compactMap(\.behind)
    let parts = waiting.map(\.openParts).reduce(0, +)
    let ofBaselines = Dictionary(waiting.flatMap(\.openOfABaseline), uniquingKeysWith: +)
      .filter { $0.value > 0 }.sorted { $0.key < $1.key }
    let saidOfParts =
      "\(parts) open part\(parts == 1 ? "" : "s") of paths that are read whole"
      + (ofBaselines.isEmpty
        ? ""
        : ", of which baselines have \(ofBaselines.map { "\($0.value) for \($0.key) alone" }.joined(separator: " and "))")
    func time(_ date: Date) -> String { reviewTimeFormat().string(from: date) }
    var said: [String] = []
    if let oldest = behind.map(\.since).min() {
      said.append(
        "\(behind.map(\.commits).reduce(0, +)) commits of \(behind.count) repositories, the oldest from "
          + time(oldest))
      if parts > 0 { said.append("and by \(saidOfParts)") }
    } else {
      said.append(parts > 0 ? saidOfParts : "nothing")
    }
    let unknown = waiting.count { !$0.isKnown }
    if unknown > 0 { said.append("\(unknown) clones could not be looked at, as said above") }
    let names = places.map(\.reviewer)
    for (one, system) in waiting.flatMap({ one in GateSystem.allCases.map { (one, $0) } }) {
      // a reviewer that the repository closes a host to has none, and is not waited for
      let ranges = names.compactMap { one.ranges[RangeKey(reviewer: $0, system: system)] }
      guard ranges.allSatisfy(\.hasFailed), let next = ranges.map(\.due).min(), next > now
      else { continue }
      said.append(
        "\(one.repository)\(system.saidBesideLinux) waits until \(time(next)), as the review of its next range failed by each reviewer: one-gate review "
          + "findings there names each failure")
    }
    said += saidOfPauses(of: nil, at: now)
    let hasNothingToDo = behind.isEmpty && parts == 0
    for one in places {
      let name = one.reviewer
      let taken = placesTaken(by: name)
      var its = hasNothingToDo && taken == 0 ? [] : ["\(taken) of \(one.atOnce) places taken"]
      if let until = resting[name] {
        its.append(
          "its quota is spent, and it is tried again at \(time(until)), or by the next run where that begins before"
        )
      }
      its += saidOfPauses(of: name, at: now)
      if places.count > 1 {
        its += GateSystem.allCases.flatMap { system in
          comesLast[system, default: []].filter { $0.reviewer == name }.map(\.repository).sorted()
            .map { $0 + system.saidBesideLinux }
        }.map {
          "it comes after the others in \($0), until a review by it there comes to a known end"
        }
      }
      if !its.isEmpty { said.append("\(name): \(its.joined(separator: ", "))") }
    }
    let waitsForAPlace = waiting.flatMap { one in GateSystem.allCases.map { (one, $0) } }.contains {
      one, system in
      guard
        !turns.contains(where: {
          $0.pair.repository == one.repository && $0.plan == nil && $0.system == system
        })
      else { return false }
      let can = rangesDue(of: one, on: system, for: names, at: now).filter {
        mayBegin($0.reviewer, at: now) && !$0.range.startsNoReviewer
      }
      return !can.isEmpty
        && can.allSatisfy { due in
          places.contains {
            $0.reviewer == due.reviewer && placesTaken(by: $0.reviewer) >= $0.atOnce
          }
        }
    }
    if waitsForAPlace {
      said.append(
        "a range is due and no place is free: \"at-once\" in the machine's file is what bounds it")
    }
    return "the work of this machine's reviewers is behind by \(said.joined(separator: "; "))"
  }

  /// What is left alone by `reviewer`, or by each where that is nil: how many repositories, where the next run knows nothing of
  /// it, and else each pause by itself.
  private func saidOfPauses(of reviewer: String?, at now: Date) -> [String] {
    let its = pauses.filter { $0.key.reviewer == reviewer && $0.value.until > now }
    let kept = its.filter { $0.value.cause.outlastsTheRun }.map { left, pause in
      let one =
        switch left.what {
        case .everythingOnLinux: "anything for Linux"
        case .rangesAndParts(let system): "a range or a part\(system.saidBesideLinux)"
        case .plan(let commit): "the plan \(commit.prefix(12))"
        }
      let whose = reviewer == nil ? "the command of \(pause.by)" : "its command"
      let why =
        pause.cause == .falseEnd
        ? "said that a review had ended, and origin has no end of it"
        : "gave no end of a review, which may go on"
      return
        "\(reviewer == nil ? "nobody is" : "it is not") given \(one) of \(left.repository) before "
        + "\(reviewTimeFormat().string(from: pause.until)), as \(whose) \(why)"
    }.sorted()
    return kept + saidOfThisRunsPauses(its)
  }

  private func saidOfThisRunsPauses(_ its: [LeftAlone: Pause]) -> [String] {
    [Pause.Cause.anError, .nothingStarted].compactMap { cause in
      let left = its.filter { $0.value.cause == cause }
      guard let last = left.values.map(\.until).max() else { return nil }
      let count = Set(left.keys.map(\.repository)).count
      let why =
        cause == .nothingStarted
        ? "as the command that a review was given to had none started, which was said as it came,"
        : "after an error, which was said as it came,"
      return
        "\(count) repositories wait \(why) until \(reviewTimeFormat().string(from: last)) at the latest, or for the "
        + "next run where that begins before"
    }
  }

  private func isLeftAlone(
    _ what: LeftAlone.What, of one: WhatWaits, by reviewer: String, at now: Date
  ) -> Bool {
    [nil, reviewer].contains { by in
      (what == .rangesAndParts(.macOS) ? [what] : [.everythingOnLinux, what]).contains {
        let left = LeftAlone(repository: one.repository, reviewer: by, what: $0)
        return pauses[left].map { $0.until > now } ?? false
      }
    }
  }

  private func mayBegin(_ reviewer: String, at now: Date) -> Bool {
    guard let until = resting[reviewer] else { return true }
    return until <= now && trials[reviewer] == nil
  }

  /// Not where it has answered, as a look lists the plan until that is noted, unless an error left the answer on origin
  /// nowhere and its time has come.
  private func mayRead(_ commit: String, of one: WhatWaits, by reviewer: String, at now: Date)
    -> Bool
  {
    if isLeftAlone(.plan(commit), of: one, by: reviewer, at: now) { return false }
    let plan = plans.first { $0.clone == one.clone && $0.commit == commit }
    return plan.map { [nil, .notNoted].contains($0.answers[reviewer]) && !$0.isFinished } ?? true
  }

  /// Keeps who is still to be asked about each plan that a look found: nobody of one that a later look finds no more, as
  /// another machine had it reviewed.
  mutating func see(_ waiting: [WhatWaits]) {
    for one in waiting {
      for at in plans.indices where plans[at].clone == one.clone {
        let now = one.plans.first { $0.commit == plans[at].commit }
        if now != nil || one.isKnown { plans[at].asked = now?.by ?? [] }
      }
      for plan in one.plans
      where !plans.contains(where: { $0.clone == one.clone && $0.commit == plan.commit }) {
        plans.append(
          PlanOfARun(
            clone: one.clone, repository: one.repository, commit: plan.commit, asked: plan.by))
      }
    }
  }

  mutating func begin(_ turn: ReviewTurn) {
    turns.append(turn)
    if let at = place(ofThePlanOf: turn) {
      // it reads the plan anew, and is waited for as if it had not answered
      plans[at].answers[turn.pair.reviewer] = nil
      plans[at].ofNoEnd.remove(turn.pair.reviewer)
      plans[at].noted.remove(turn.pair.reviewer)
    }
    if turn.takesAPlace, resting[turn.pair.reviewer] != nil { trials[turn.pair.reviewer] = turn }
  }

  private func place(ofThePlanOf turn: ReviewTurn) -> Int? {
    plans.firstIndex { $0.clone == turn.clone && $0.commit == turn.plan }
  }

  /// `now` is when the end came. A review that was under way before the quota was spent says nothing of whether it is back.
  mutating func end(_ turn: ReviewTurn, as end: EndOfATurn, at now: Date) {
    let reviewer = turn.pair.reviewer
    if let at = turns.firstIndex(of: turn) { turns.remove(at: at) }
    if let at = place(ofThePlanOf: turn) {
      plans[at].answers[reviewer] = end.answerOnAPlan
      if end == .noEndCame { plans[at].ofNoEnd.insert(reviewer) }
    }
    func leaveAlone(
      by one: String?, _ what: LeftAlone.What, for rest: TimeInterval,
      as cause: Pause.Cause = .anError
    ) {
      let left = LeftAlone(repository: turn.pair.repository, reviewer: one, what: what)
      pauses[left] = Pause(until: now.addingTimeInterval(rest), by: reviewer, cause: cause)
    }
    let its = turn.plan.map(LeftAlone.What.plan) ?? .rangesAndParts(turn.system)
    // a machine of one system that takes nothing says nothing of those of the other
    let allOfItsSystem = turn.system == .linux ? LeftAlone.What.everythingOnLinux : its
    switch end {
    case .noEndCame, .falseEnd: comesLast[turn.system, default: []].insert(turn.pair)
    // of these nothing is known of a review by it
    case .notBegun, .nothingStarted: break
    case .done where !turn.takesAPlace: break
    default: comesLast[turn.system]?.remove(turn.pair)
    }
    switch end {
    case .quotaSpent, .answered(.quotaSpent):
      resting[reviewer] = now.addingTimeInterval(rests.ofASpentQuota)
      trials[reviewer] = nil
      return
    case .notBegun: leaveAlone(by: reviewer, its, for: rests.ofNoReview)
    case .notNoted:
      // of a plan another may answer at once, as work waits for it
      leaveAlone(by: turn.plan == nil ? nil : reviewer, its, for: rests.ofALostEnd)
    case .nothingStarted:
      leaveAlone(by: reviewer, allOfItsSystem, for: rests.ofNoEnd, as: .nothingStarted)
    case .noEndCame:
      leaveAlone(by: reviewer, allOfItsSystem, for: rests.ofNoEnd, as: .noEndCame)
      leaveAlone(by: nil, its, for: rests.ofNoEnd, as: .noEndCame)
    // that command has ended, so that no review goes on beside which another's would be a second one of the same
    case .falseEnd: leaveAlone(by: reviewer, its, for: rests.ofALostEnd, as: .falseEnd)
    case .done, .failed, .failedOnceNoted, .answered: break
    }
    guard trials[reviewer] == turn else { return }
    trials[reviewer] = nil
    // else nobody has asked the reviewer yet whether its quota is back
    if ![.notBegun, .nothingStarted, .noEndCame, .falseEnd].contains(end) {
      resting[reviewer] = nil
    }
  }

  /// The plans of which what did not finish is to be noted now: a review of it finished, or none of `reviewers` is left to ask,
  /// as each has answered that was to be asked (`unasked`).
  func plansAnswered(by reviewers: [String]) -> [PlanOfARun] {
    plans.filter { plan in
      !plan.leftToNote.isEmpty && (plan.isFinished || unasked(of: plan, by: reviewers).isEmpty)
    }
  }

  /// Those that are still to read `plan`, or read it now, by what this run knows: each that has given no answer on this very
  /// plan. So is one whose quota was found spent by another review, within its rest (`resting`) and after it: a spent quota that
  /// is noted lets the work through with nobody having read the plan, and an hour is little beside that. The wait has an end, as
  /// the run goes on until that one is tried again (`restsWaitedFor`), with a plan first. A command by hand (`reviewPlan`) goes by the same: of a
  /// reviewer that it did not ask it says that it could still read the plan. One that the machine's file gives no more is not
  /// waited for, unless its review of the plan was given out and came to no end.
  func unasked(of plan: PlanOfARun, by reviewers: [String]) -> [String] {
    if plan.isFinished { return [] }
    return plan.asked.filter { reviewer in
      let isUnderWay = turns.contains {
        $0.clone == plan.clone && $0.pair.reviewer == reviewer && $0.plan == plan.commit
      }
      return plan.answers[reviewer] == nil
        && (reviewers.contains(reviewer) || isUnderWay || plan.ofNoEnd.contains(reviewer))
    }
  }

  /// The plans with an answer that is to be noted and waits for those of `reviewers` whose rest after a spent quota was not over
  /// at `look`, the last look, with when the first of them is tried again. The run goes on for these though nothing is under
  /// way: the next one would know nothing of the rest nor of the answer, and could come to the same place each time.
  func restsWaitedFor(by reviewers: [String], at look: Date) -> [(
    plan: PlanOfARun, reviewers: [String], until: Date
  )] {
    plans.filter { !$0.leftToNote.isEmpty }.compactMap { plan in
      let waited = unasked(of: plan, by: reviewers).filter { name in
        resting[name].map { $0 > look } ?? false
      }
      return waited.compactMap { resting[$0] }.min().map { (plan, waited, $0) }
    }
  }

  /// The plans that a reviewer read without finishing and another was still to read: nothing says so on origin, as what is
  /// noted of the first would speak for the other.
  func plansLeftUnnoted() -> [PlanOfARun] {
    plans.filter { !$0.leftToNote.isEmpty }
  }

  /// The answers of `plan` were to be noted at `now`, and those of the reviewers `notNoted` are on origin nowhere all the same: a
  /// review that failed was made and is lost, and one that a spent quota ended was none.
  mutating func setNoted(_ plan: PlanOfARun, but notNoted: [String] = [], at now: Date) {
    guard let at = plans.firstIndex(where: { $0.clone == plan.clone && $0.commit == plan.commit })
    else { return }
    for reviewer in notNoted where plan.leftToNote[reviewer] != nil {
      let left = LeftAlone(
        repository: plan.repository, reviewer: reviewer, what: .plan(plan.commit))
      let wasNoReview = plan.answers[reviewer] == .quotaSpent
      pauses[left] = Pause(
        until: now.addingTimeInterval(wasNoReview ? rests.ofNoReview : rests.ofALostEnd),
        by: reviewer, cause: .anError)
      plans[at].answers[reviewer] = .notNoted
    }
    plans[at].noted.formUnion(Set(plan.answers.keys).subtracting(notNoted))
  }
}
