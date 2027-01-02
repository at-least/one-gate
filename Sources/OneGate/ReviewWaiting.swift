import Foundation
import Synchronization

/// How many clones a look fetches side by side. A fetch mostly waits for origin, so twenty one after another take a minute;
/// and an ssh server begins to turn connections away at ten that have not signed in yet (sshd's MaxStartups), among which it
/// counts the fetches and pushes of the reviews under way.
let clonesLookedAtAtOnce = 6

/// How long a run waits for a review's end before it looks at the clones again all the same, in seconds: a plan pushed while
/// one long review is under way finds a free place then. As long as the timer waited between two runs, which each looked once.
let lookAgainAfter = 10 * 60

/// How long `one-gate review branch`, once it waits, tries again a fetch of origin of which nothing tells whether a wait mends
/// it, in seconds: an origin that is restarted, or a network that takes packets and gives none back, is there again within it
/// most often, and one that is not is told to whoever waits before the day is over.
let fetchesOfNoKnownCause = 60 * 60

/// The times a run goes by, in seconds, which a test makes small. Nothing bounds the run itself, so the bound of each review
/// is all that ends a reviewer that answers nothing.
struct TimesOfARun: Sendable {
  var ofAPlan = reviewBound
  /// Of a range, and of a part of a path.
  var ofARange = rangeReviewBound
  /// What the command that a review is given to has beside the review's own bound.
  var aroundAGivenReview = timeAroundAGivenReview
  var untilTheNextLook = lookAgainAfter
  var afterAnError = RestsAfterAnError()
  /// How long `one-gate review branch` waits before it asks a command again that started nothing.
  var untilABranchIsAskedAgain = 60
  /// How long it goes on asking where the fetch before that fails each time for a cause that git's words do not tell.
  var ofFetchesOfNoKnownCause = fetchesOfNoKnownCause
}

/// `one-gate review waiting --each <folder of clones> [--repository <folder>]…`, for the timer of the machine that
/// reviews: what waits in the clones is reviewed side by side, each review by one of the reviewers and on a thread of its own,
/// as many of a reviewer at once as its `at-once` says. The thread that runs the command alone owns what is under way: it looks at the clones, begins
/// what `ReviewsUnderWay.whatBegins` gives, waits until a review ends, or for `lookAgainAfter`, takes its end as a value and
/// looks again, until nothing is under way and nothing begins. A spent quota has that reviewer begin nothing for
/// `quotaRest`, and ends no review of another: the run neither ends for it nor waits for it alone, but where it is still to read
/// a plan that another did not finish (`ReviewsUnderWay.restsWaitedFor`).
///
/// The machine's file is read anew at each look, and the clones are listed anew: where one is refused nothing more begins,
/// and the run ends refused with it once what is under way has ended. Nor does anything begin where the program's own file is
/// another version by then, or where the file gives another `memory`: the run says so and ends well, and the timer starts the
/// next one, which has the new version, or sets that bound.
///
/// The reviews of a reviewer whose entry has `given-to` are made by no thread of the run: each has that command make it, and
/// waits for its end (`turnHad`). All else is as with one that reviews here.
///
/// A clone `whyNothingIsReviewed` names a reason for is passed over before anything of it is fetched, and said. A clone that
/// cannot be looked at, or a review that fails, is said and the rest go on; it ends refused where any did. After a signal
/// nothing more begins, and the run ends once each review under way has.
func reviewWaiting(
  _ words: [String], from folder: String, home: String, times: TimesOfARun = TimesOfARun(),
  say: @escaping @Sendable (Line) -> Void
) throws {
  var run = RunOfReviews(
    given: try WhatARunIsGiven(
      words, from: folder, by: ReviewMachineFile(home: home), home: home),
    program: try ProgramOfARun(startedAs: wordsOfTheGate.first ?? ""),
    home: home, times: times, say: say
  ) { try WhatARunIsGiven(words, from: folder, by: $0, home: home, before: $1) }
  // the one place of the run but what this thread does in it: the threads it starts say none of their own
  try during("the reviews of what waits") { try run.goOn() }
}

/// What the machine gives a run, by its file and the command's words, as it stands at one look.
private struct WhatARunIsGiven {
  let machine: ReviewMachineFile
  let reviewers: [Reviewer]
  let clones: [String]
  /// The address of the findings, which each review is given as it begins, so that it writes them though the machine's file is
  /// refused by then.
  let findings: String

  /// `before` is what the look before gave, nil as the run begins. The sandbox that asks what every review's holds is
  /// started then, and again only where the file gives other reviewers or tools: one that fails to start for a moment on a
  /// busy machine is to end no run. A review that meets a machine which starts none fails, and is due again a day later. Nor is
  /// the bound of all reviews set but as the run begins: where another is given by then, the run ends (`readWhatIsGiven`).
  init(
    _ words: [String], from folder: String, by file: ReviewMachineFile, home: String,
    before: WhatARunIsGiven? = nil
  ) throws {
    machine = file
    findings = try machine.findingsOrigin()
    reviewers = try before == nil ? machine.reviewersWithinTheMemory() : machine.givenReviewers()
    try refuseFilesThatAreMissing(for: reviewers, shown: machine.shown, home: home)
    if before?.reviewers != reviewers || before?.machine.shown != machine.shown {
      try refuseProgramsThatNoSandboxHolds(for: reviewers, shown: machine.shown)
    }
    clones = try OneGate.clones(named: words, from: folder, command: "one-gate review waiting")
  }
}

/// What the threads of a run send to the thread that runs the command, which alone takes it out. Its lock is held for one
/// append or one taking out: a thread that runs no task can await no stream or actor. It holds the end of each review under
/// way at the most.
private final class EndsSent: Sendable {
  // one-owner: synchronous-caller: a review ends in the block of a Thread, which the system calls and which can await nothing
  private let sent = Mutex<[EndSent]>([])
  // one-owner: synchronous-caller: the thread that runs the command waits by it for those blocks, and can await nothing either
  private let came = DispatchSemaphore(value: 0)

  func send(_ one: EndSent) {
    sent.withLock { $0.append(one) }
    came.signal()
  }

  /// Each that came since the last call, one at the least, for which it waits, or none after so many `seconds`.
  func next(within seconds: Int) -> [EndSent] {
    let limit = DispatchTime.now() + .seconds(seconds)
    while true {
      guard came.wait(timeout: limit) == .success else { return [] }
      let all = sent.withLock { sent in
        defer { sent = [] }
        return sent
      }
      // the signals of several that were taken out together are left over
      if !all.isEmpty { return all }
    }
  }
}

private struct EndSent: Sendable {
  let turn: ReviewTurn
  let end: EndOfATurn
}

/// A run of `one-gate review waiting`, owned by the thread that runs the command.
private struct RunOfReviews {
  /// As it was at the last look that was not refused.
  private var given: WhatARunIsGiven
  private var program: ProgramOfARun
  private let home: String
  private let times: TimesOfARun
  private let say: @Sendable (Line) -> Void
  private let readAnew: (ReviewMachineFile, _ before: WhatARunIsGiven) throws -> WhatARunIsGiven

  private let began = ContinuousClock.now
  private let ends = EndsSent()
  private var underWay: ReviewsUnderWay
  /// Each once, in the order they failed.
  private var failed: [String] = []
  /// What the last look said, of which the next says nothing again.
  private var saidLast: Set<String> = []
  /// What waited at the last look.
  private var waiting: [WhatWaits] = []
  /// What stands on this machine for the next run of each repository, by its name.
  private var kept: [String: PausesOfARepository] = [:]
  /// Whether a review ended since the last look.
  private var hasEnded = false
  private var looks = 0
  /// When the last look began, nil before the first.
  private var looked: Date?
  /// What was said of the rests that the run waits for.
  private var saidToWait: Set<String> = []
  /// How many turns each reviewer had, by what they were of.
  private var turnsHad: [String: [String: Int]] = [:]
  /// Each reviewer the machine's file gave at a look, as it gave it last, by when it first did.
  private var known: [Reviewer]
  /// Why nothing more begins, nil while it does.
  private var stops: WhyItStops?

  private enum WhyItStops {
    /// Of the machine's file, or of what it names.
    case refused(any Error)
    /// By what the program is now, or the memory of all reviews, which the next run goes by.
    case leftToTheNextRun
  }

  init(
    given: WhatARunIsGiven, program: ProgramOfARun, home: String, times: TimesOfARun,
    say: @escaping @Sendable (Line) -> Void,
    readAnew: @escaping (ReviewMachineFile, WhatARunIsGiven) throws -> WhatARunIsGiven
  ) {
    self.given = given
    self.program = program
    self.home = home
    self.times = times
    self.say = say
    self.readAnew = readAnew
    underWay = ReviewsUnderWay(rests: times.afterAnError)
    known = given.reviewers
  }

  /// Throws once nothing is under way any more, and never before.
  mutating func goOn() throws {
    while true {
      if looks > 0 { readWhatIsGiven() }
      if stops == nil {
        let isTheFirst = looks == 0
        lookAndBegin()
        // a look that no end led to says nothing, but for the first, as nothing of it is news, nor does the last one, whose
        // lines are the run's last
        if isTheFirst || hasEnded, !underWay.turns.isEmpty { sayHowFarBehind() }
        hasEnded = false
        // of which the look may have found that no other is left to ask
        noteWhatWasAnswered()
      }
      // what a signal ends is waited for too, as each deletes what it made
      guard !underWay.turns.isEmpty else {
        guard waitForARest() else { break }
        continue
      }
      for one in ends.next(within: times.untilTheNextLook) { take(one.end, of: one.turn) }
      noteWhatWasAnswered()
    }
    // nothing begins by it any more: it tells what is left
    if hasEnded { look() }
    if let status = interruptedStatus { throw Refused("ended by a signal", end: .exited(status)) }
    try sayTheEnd()
  }

  /// With nothing under way, waits until a reviewer is tried again whose quota was spent and that is still to read a plan, or
  /// for `lookAgainAfter`, and says why: false where there is none, or nothing more begins, or once a signal came.
  private mutating func waitForARest() -> Bool {
    guard stops == nil, interruptingSignal == nil, let looked else { return false }
    let waited = underWay.restsWaitedFor(by: given.reviewers.map(\.name), at: looked)
    guard let first = waited.map(\.until).min() else { return false }
    for (plan, reviewers, until) in waited {
      let line =
        "the run goes on until \(reviewTimeFormat().string(from: until)) with nothing under way, as the review of the plan "
        + "\(plan.commit.prefix(12)) of \(plan.clone) by \(plan.leftToNote.keys.sorted().joined(separator: ", ")) did not "
        + "finish, which is noted once \(reviewers.joined(separator: ", ")), tried again by then, has read it too"
      if saidToWait.insert(line).inserted { say(.passed("one-gate review: \(line)")) }
    }
    let limit = min(first, Date().addingTimeInterval(TimeInterval(times.untilTheNextLook)))
    // in short sleeps, as a signal ends the run at once
    while Date() < limit, interruptingSignal == nil {
      Thread.sleep(forTimeInterval: min(0.2, max(0, limit.timeIntervalSinceNow)))
    }
    return interruptingSignal == nil
  }

  /// What the machine gives is read again, and whether the program is still the one that runs. One that is not, another memory
  /// of all reviews, or anything refused, is said and has nothing more begin. The memory is no bound to set on reviews that
  /// are under way: by a lower one the kernel could kill them, and each would be noted as its range's failure.
  private mutating func readWhatIsGiven() {
    guard stops == nil, interruptingSignal == nil else { return }
    let ending = "nothing more is begun, and the run ends once what is under way has"
    do {
      if let why = try program.whyReplaced() {
        stops = .leftToTheNextRun
        return say(
          .passed("one-gate review: \(why), so \(ending): the next run is the new version's"))
      }
      let file = try ReviewMachineFile(home: home)
      _ = try file.givenReviewers()
      let before = given.machine.memoryOfTheReviewsHere
      if let now = file.memoryOfTheReviewsHere, now.bytes != before?.bytes {
        stops = .leftToTheNextRun
        return say(
          .passed(
            "one-gate review: the \"memory\" of the machine's file \(reviewFileInHome) is \(now.written) now, and this run "
              + "began with \(before?.written ?? "none, as no reviewer reviewed here"), so \(ending): the next run sets it"
          ))
      }
      given = try readAnew(file, given)
      for reviewer in given.reviewers {
        if let at = known.firstIndex(where: { $0.name == reviewer.name }) {
          known[at] = reviewer
        } else {
          known.append(reviewer)
        }
      }
    } catch {
      if interruptingSignal != nil { return }
      stops = .refused(error)
      say(.failed("one-gate review: \(ending), as \(error)"))
    }
  }

  private func sayTheEnd() throws {
    for plan in underWay.plansLeftUnnoted() {
      let unfinished = plan.leftToNote.keys.sorted()
      let left = underWay.unasked(of: plan, by: given.reviewers.map(\.name))
      let why =
        left.isEmpty
        ? "the run ended before that" : "\(left.joined(separator: ", ")) has not read it yet"
      say(
        .passed(
          "one-gate review: that the review of the plan \(plan.commit.prefix(12)) of \(plan.clone) by "
            + "\(unfinished.joined(separator: ", ")) did not finish is noted nowhere, as \(why): the next run has it reviewed"
        ))
    }
    let had = known.map { reviewer in
      let turns = (turnsHad[reviewer.name] ?? [:]).sorted { $0.key < $1.key }
        .map { "\($0.key) \($0.value)" }.joined(separator: ", ")
      return "\(reviewer.name): \(turns.isEmpty ? "nothing begun" : turns)"
        + (underWay.resting[reviewer.name] != nil
          ? ", and its quota is spent, so the next run tries again" : "")
    }
    let summary =
      "\(given.clones.count) clones looked at \(looks) time\(looks == 1 ? "" : "s"); \(had.joined(separator: "; ")) "
      + "(\(seconds(since: began))s)"
    say(.passed("one-gate review: \(summary)"))
    sayHowFarBehind()
    var refused =
      failed.isEmpty ? [] : ["failed: \(failed.joined(separator: ", ")), each said above"]
    if case .refused(let error) = stops { refused.append("nothing more was begun, as \(error)") }
    guard refused.isEmpty else { throw Refused(refused.joined(separator: "; ")) }
  }

  /// `what` failed, whose reason is said or was.
  private mutating func fails(_ what: String) {
    if !failed.contains(what) { failed.append(what) }
  }

  /// One line for the work of all reviewers.
  private func sayHowFarBehind() {
    if interruptingSignal != nil { return }
    say(
      .passed(
        "one-gate review: \(underWay.howFarBehind(places, waiting: waiting, at: Date()))"))
  }

  /// In the order of the machine's file.
  private var places: [PlacesOfAReviewer] {
    given.reviewers.map { PlacesOfAReviewer(reviewer: $0.name, atOnce: $0.atOnce) }
  }

  private mutating func lookAndBegin() {
    guard let now = look() else { return }
    underWay.see(waiting)
    for turn in underWay.whatBegins(of: waiting, places: places, at: now) { begin(turn, at: now) }
  }

  /// Looks at each clone, keeps what waits there and says what the last look did not: when it began, nil where a signal
  /// came.
  @discardableResult
  private mutating func look() -> Date? {
    if interruptingSignal != nil { return nil }
    looks += 1
    let (machine, reviewers, home, isTheFirst, now) = (
      given.machine, given.reviewers, home, looks == 1, Date()
    )
    looked = now
    let found = during("the look at the clones") {
      eachOnAThread(given.clones, atMost: clonesLookedAtAtOnce) { clone in
        besideTheThreadThatSaysThePlace {
          OneGate.look(
            at: clone, for: reviewers, of: machine, home: home, now: now, isTheFirst: isTheFirst)
        }
      }
    }
    // what a signal ended says nothing of the clones
    if interruptingSignal != nil { return nil }
    var saidNow: Set<String> = []
    for one in found {
      for line in one.said where saidNow.insert(line).inserted && !saidLast.contains(line) {
        say(.passed("one-gate review: \(line)"))
      }
      for failure in one.failed {
        let line = "\(failure.what): \(failure.why)"
        if saidNow.insert(line).inserted, !saidLast.contains(line) {
          say(.failed("one-gate review: \(line)"))
        }
        fails(failure.what)
      }
    }
    saidLast = saidNow
    waiting = found.compactMap(\.waiting)
    for one in found {
      guard let repository = one.waiting?.repository, let its = one.kept else { continue }
      kept[repository] = its
      underWay.take(its, of: repository)
      keepPauses(of: repository)
    }
    return now
  }

  /// Writes for the next run what this one knows of `repository`, where that is not what stands there: as each review ends, so
  /// before the run can.
  private mutating func keepPauses(of repository: String) {
    let now = underWay.toKeep(
      of: repository, among: given.reviewers.map(\.name), at: Date())
    guard now != kept[repository, default: PausesOfARepository()] else { return }
    do {
      try now.write(of: repository, home: home)
      kept[repository] = now
    } catch {
      say(.failed("one-gate review: \(error)"))
      fails(PausesOfARepository.file(of: repository, home: home))
    }
  }

  private mutating func begin(_ turn: ReviewTurn, at now: Date) {
    guard let reviewer = given.reviewers.first(where: { $0.name == turn.pair.reviewer }) else {
      return
    }
    underWay.begin(turn)
    turnsHad[reviewer.name, default: [:]][turn.kind.counted, default: 0] += 1
    let (shown, findings, home) = (given.machine.shown, given.findings, home)
    let (times, ends, say) = (times, ends, naming(turn.pair, on: turn.system, say))
    let reviewers = given.reviewers
    let carried = CarriedToAThread()
    let thread = Thread {
      let end = carried.given {
        besideTheThreadThatSaysThePlace {
          turn.made(
            by: reviewer, among: reviewers, shown: shown, findings: findings, home: home,
            times: times,
            dueAt: now, say: say)
        }
      }
      ends.send(EndSent(turn: turn, end: end))
    }
    // the main thread's, on which a call by hand reviews, and macOS gives others 512 KB
    thread.stackSize = 8 << 20
    thread.start()
  }

  private mutating func take(_ end: EndOfATurn, of turn: ReviewTurn) {
    hasEnded = true
    underWay.end(turn, as: end, at: Date())
    keepPauses(of: turn.pair.repository)
    switch end {
    case .failed, .notBegun, .notNoted, .failedOnceNoted, .falseEnd:
      fails("\(turn.clone) by \(turn.pair.reviewer)")
    case .done, .quotaSpent, .answered, .nothingStarted, .noEndCame: break
    }
  }

  /// What did not finish of each plan for which no reviewer is left to ask is noted, by this thread, as that takes seconds.
  private mutating func noteWhatWasAnswered() {
    if interruptingSignal != nil { return }
    for plan in underWay.plansAnswered(by: given.reviewers.map(\.name)) {
      // one with no note is given each time, as a spent quota is not to speak for it
      let answers = known.compactMap { reviewer in
        (plan.leftToNote[reviewer.name]
          ?? plan.answers[reviewer.name].flatMap { $0 == .notNoted ? $0 : nil })
          .map { (reviewer: reviewer, answer: $0) }
      }
      var notNoted = Array(plan.leftToNote.keys)
      defer { underWay.setNoted(plan, but: notNoted, at: Date()) }
      do {
        let toReview = try PlanToReview(
          plan.commit, in: plan.clone, of: plan.repository)
        let unfinished = try noteWhatDidNotFinish(
          of: toReview, answers, unasked: [], home: home, say: say)
        for name in unfinished.failed { fails("\(plan.clone) by \(name)") }
        notNoted = unfinished.notNoted
        try sayWhatTheGateDoes(with: toReview, by: given.reviewers, say: say)
      } catch {
        // a signal's own line says what it ended
        if interruptingSignal != nil { return }
        let its = "\(plan.clone) \(plan.commit.prefix(12))"
        say(
          .failed(
            "one-gate review: \(its): \(saidOfAnEnd(by: error, in: "the note of the plan \(its)"))")
        )
        fails(plan.clone)
      }
    }
  }
}

extension ReviewTurn.Kind {
  /// What the last line counts such turns as.
  fileprivate var counted: String {
    switch self {
    case .plan: "plans"
    case .range(let system): "ranges\(system.saidBesideLinux)"
    case .rangeOfNoReviewer(let system): "ranges\(system.saidBesideLinux) that ask nobody anything"
    case .part(let system): "parts of paths\(system.saidBesideLinux)"
    }
  }
}

extension ReviewTurn {
  /// The turn had, on the thread that calls: every error of it is said here and is its end, a signal's too, whose own last
  /// line is the command's.
  fileprivate func made(
    by reviewer: Reviewer, among all: [Reviewer], shown: [String], findings: String, home: String,
    times: TimesOfARun, dueAt now: Date, say: (Line) -> Void
  ) -> EndOfATurn {
    var stage = StageOfATurn.beforeTheReviewer
    do {
      let asked: TurnAsked =
        switch kind {
        case .plan(let commit):
          .plan(try PlanToReview(commit, in: clone, of: pair.repository), .unlessNoted)
        case .range, .rangeOfNoReviewer:
          .range(
            .next(dueAt: now), for: system, findings: findings, startsAReviewer: takesAPlace)
        case .part: .part(.due(at: now), for: system, findings: findings)
        }
      let had = try turnHad(
        asked, of: clone, by: reviewer, among: all, shown: shown, home: home, times: times,
        reaches: { stage = $0 }, say: say)
      guard let had else { return .done }
      if let why = had.failure {
        say(
          .failed("one-gate review: \(why)\(said(ofWhatFollows: had.end, by: times.afterAnError))"))
      }
      return had.end
    } catch {
      let end = stage.end(by: error)
      let known = end == .notBegun && !(error is NotSignedIn) ? "; no reviewer was started" : ""
      // after a signal the points that were not told are said too, as nothing else tells anyone to send them
      if interruptingSignal == nil || error is PointsNotTold {
        say(
          .failed(
            "one-gate review: \(saidOfAnEnd(by: error, in: "the review of \(clone) by \(pair.reviewer)"))\(known)"
              + said(ofWhatFollows: end, by: times.afterAnError)))
      }
      return end
    }
  }

  private func said(ofWhatFollows end: EndOfATurn, by rests: RestsAfterAnError) -> String {
    func again(in rest: TimeInterval) -> String {
      "it is tried again in \(Int(rest / 60)) minutes, or by the next run where that begins before"
    }
    return
      switch end
    {
    case .notBegun: ", so \(again(in: rests.ofNoReview))"
    case .notNoted:
      "; the review's end is not on origin: one-gate review send of the folder that a line before names sends what was "
        + "kept, and else \(again(in: rests.ofALostEnd))"
    case .nothingStarted:
      "; the command is given nothing of \(pair.repository)\(system.saidBesideLinux) by \(pair.reviewer) for \(Int(rests.ofNoEnd / 60)) minutes, or "
        + "until the next run where that begins before"
    case .noEndCame:
      "; the command is given nothing of \(pair.repository)\(system.saidBesideLinux) by \(pair.reviewer) for \(Int(rests.ofNoEnd / 60)) minutes, and nobody "
        + "else has this review for as long, by the next run neither; after that \(pair.reviewer) comes after the others there"
    case .falseEnd:
      "; the command is given \(plan == nil ? "no range and no part of \(pair.repository)\(system.saidBesideLinux)" : "this plan") by \(pair.reviewer) for "
        + "\(Int(rests.ofALostEnd / 60)) minutes, by the next run neither, and \(pair.reviewer) comes after the others there, "
        + "who may have it at once"
    case .failedOnceNoted: "; its end is on origin, so it is not made again"
    case .done, .failed, .quotaSpent, .answered: ""
    }
  }
}
