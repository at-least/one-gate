import Foundation
import Testing

@testable import OneGate

// What a run of one-gate review waiting begins next, by values alone.

private func time(_ seconds: Double) -> Date { Date(timeIntervalSince1970: seconds) }

private func pair(_ reviewer: String, _ repository: String) -> ReviewerOfARepository {
  ReviewerOfARepository(reviewer: reviewer, repository: repository)
}

/// What waits in the clone `/<repository>` for each of `reviewers`: what is due at one time for all of them.
private func waits(
  _ repository: String, for reviewers: [String] = ["fake"], plans: [String] = [],
  on system: GateSystem = .linux, range: Double? = nil, asksNobody: Bool = false,
  part: Double? = nil
) -> WhatWaits {
  func ofEach<Key: Hashable, Value>(_ value: Value?, by key: (String) -> Key) -> [Key: Value] {
    value.map { one in Dictionary(uniqueKeysWithValues: reviewers.map { (key($0), one) }) } ?? [:]
  }
  return WhatWaits(
    clone: "/\(repository)", repository: repository,
    plans: plans.map { PlanThatWaits(commit: $0, by: reviewers) },
    ranges: ofEach(range.map { RangeThatWaits(due: time($0), startsNoReviewer: asksNobody) }) {
      RangeKey(reviewer: $0, system: system)
    },
    partsDue: ofEach(part.map(time)) { $0 })
}

private let bothOfThem = ["fake", "other"]

private func turn(_ repository: String, _ kind: ReviewTurn.Kind, by reviewer: String = "fake")
  -> ReviewTurn
{
  ReviewTurn(clone: "/\(repository)", pair: pair(reviewer, repository), kind: kind)
}

private func places(_ atOnce: Int, of reviewer: String = "fake") -> [PlacesOfAReviewer] {
  [PlacesOfAReviewer(reviewer: reviewer, atOnce: atOnce)]
}

extension ReviewsUnderWay {
  /// A run that has `turns` under way.
  fileprivate init(_ turns: [ReviewTurn]) {
    self.init()
    for turn in turns { begin(turn) }
  }
}

/// Of the ranges waiting the one due longest has the free place, as many as there are places, and none before it is due.
@Test func theRangesDueLongestHaveTheFreePlaces() {
  let waiting = [waits("x", range: 30), waits("y", range: 10), waits("z", range: 20)]
  let run = ReviewsUnderWay()
  #expect(
    run.whatBegins(of: waiting, places: places(1), at: time(25)) == [turn("y", .range(.linux))])
  #expect(
    run.whatBegins(of: waiting, places: places(3), at: time(25))
      == [turn("y", .range(.linux)), turn("z", .range(.linux))])
  #expect(run.whatBegins(of: waiting, places: places(3), at: time(9)) == [])
}

/// A repository has one review of its ranges and parts at a time, whoever makes it, and the free places go to the ranges due
/// longest of others, each to the first reviewer of the file that has one.
@Test func aRepositoryHasOneReviewAtATimeAndTheFirstWithAPlaceMakesIt() {
  let waiting = [
    waits("x", for: bothOfThem, range: 10), waits("y", for: bothOfThem, range: 20),
    waits("z", for: bothOfThem, range: 15), waits("w", for: bothOfThem, range: 30, part: 5),
  ]
  let run = ReviewsUnderWay([turn("x", .range(.linux))])
  let both = places(2) + places(1, of: "other")
  #expect(
    run.whatBegins(of: waiting, places: both, at: time(25))
      == [turn("z", .range(.linux)), turn("y", .range(.linux), by: "other")])
  #expect(
    run.whatBegins(of: waiting, places: both.reversed(), at: time(25))
      == [turn("z", .range(.linux), by: "other"), turn("y", .range(.linux))])
  #expect(run.whatBegins(of: waiting, places: places(1), at: time(25)) == [])
  // nor is a part read beside the range of another reviewer
  let reading = ReviewsUnderWay([turn("w", .range(.linux), by: "other")])
  #expect(
    reading.whatBegins(of: [waiting[3]], places: places(1), at: time(25)) == [])
}

/// A range that one reviewer failed is not due for it, and goes to the next in the file at once.
@Test func aRangeGoesToTheFirstForWhichItIsDue() {
  var one = waits("x", range: 90)
  one.ranges[RangeKey(reviewer: "other", system: .linux)] = RangeThatWaits(
    due: time(10), startsNoReviewer: false)
  let both = places(1) + places(1, of: "other")
  #expect(
    ReviewsUnderWay().whatBegins(of: [one], places: both, at: time(25))
      == [turn("x", .range(.linux), by: "other")])
  #expect(
    ReviewsUnderWay().whatBegins(of: [one], places: both, at: time(95)) == [
      turn("x", .range(.linux))
    ])
}

/// What a reviewer cannot have, as the repository closes a host that it needs, is the next one's at once, and nobody's where there is
/// none; a range that asks nobody anything starts no reviewer and stays.
@Test func whatOneReviewerCannotHaveIsTheOthers() {
  let all = waits("x", for: bothOfThem, plans: ["a"], range: 10, part: 5)
  #expect(all.without([]) == all)
  let one = all.without(["fake"])
  #expect(one.kindsDue(at: time(25)) == all.kindsDue(at: time(25)))
  #expect(
    ReviewsUnderWay().whatBegins(
      of: [one], places: places(2) + places(2, of: "other"), at: time(25))
      == [turn("x", .plan(commit: "a"), by: "other"), turn("x", .range(.linux), by: "other")])
  #expect(one.without(["other"]).kindsDue(at: time(25)) == [0, 0, 0])
  let asksNobody = waits("x", range: 10, asksNobody: true)
  #expect(asksNobody.without(["fake"]) == asksNobody)
}

/// A plan has one reader at a time, beside a range of its repository, and goes to the next one where the first failed or has no
/// quota; once anybody finished it, nobody is asked any more.
@Test func aPlanGoesToTheNextReviewerWhereTheFirstDidNotFinish() {
  let waiting = [waits("x", for: bothOfThem, plans: ["a"])]
  let both = places(2) + places(2, of: "other")
  let plan = ReviewTurn.Kind.plan(commit: "a")
  let (first, second) = (turn("x", plan), turn("x", plan, by: "other"))
  for end in [
    EndOfATurn.answered(.failed(why: "it broke", told: "it broke")), .answered(.quotaSpent),
    .failed, .answered(.unfinishedAndNoted), .notBegun, .notNoted, .nothingStarted, .falseEnd,
  ] {
    var run = ReviewsUnderWay([turn("x", .range(.linux), by: "other")])
    run.see(waiting)
    #expect(run.whatBegins(of: waiting, places: both, at: time(25)) == [first], "\(end)")
    run.begin(first)
    #expect(run.whatBegins(of: waiting, places: both, at: time(25)) == [], "\(end)")
    run.end(first, as: end, at: time(26))
    #expect(run.whatBegins(of: waiting, places: both, at: time(27)) == [second], "\(end)")
    run.begin(second)
    #expect(run.plansAnswered(by: bothOfThem) == [], "\(end)")
    run.end(second, as: .answered(.finished), at: time(28))
    #expect(
      run.whatBegins(of: waiting, places: both, at: time(28 + 2 * rangeWait)) == [], "\(end)")
  }
}

/// A plan holds work back, so it has a free place before every range, however long that is due; one that was answered in
/// this run is not begun again, though a look may still find it with no note.
@Test func aPlanHasAFreePlaceBeforeEveryRange() {
  let waiting = [waits("x", range: 10), waits("y", plans: ["a", "b"], range: 5)]
  var run = ReviewsUnderWay()
  run.see(waiting)
  let first = turn("y", .plan(commit: "a"))
  #expect(run.whatBegins(of: waiting, places: places(1), at: time(25)) == [first])
  #expect(
    run.whatBegins(of: waiting, places: places(3), at: time(25))
      == [first, turn("y", .plan(commit: "b")), turn("y", .range(.linux))])
  run.begin(first)
  run.end(first, as: .answered(.failed(why: "it broke", told: "it broke")), at: time(25))
  #expect(
    run.whatBegins(of: waiting, places: places(1), at: time(25))
      == [turn("y", .plan(commit: "b"))])
}

/// A range that asks nothing of a reviewer is noted beside whatever is under way, and leaves the place to the next one.
@Test func aRangeThatAsksNobodyTakesNoPlace() {
  let waiting = [waits("x", range: 10, asksNobody: true), waits("y", range: 20)]
  let both = [turn("x", .rangeOfNoReviewer(.linux)), turn("y", .range(.linux))]
  #expect(ReviewsUnderWay().whatBegins(of: waiting, places: places(1), at: time(25)) == both)
  let full = ReviewsUnderWay([turn("z", .range(.linux))])
  #expect(full.whatBegins(of: waiting, places: places(1), at: time(25)) == [both[0]])
  #expect(ReviewsUnderWay(both).placesTaken(by: "fake") == 1)
}

/// The part of a path that is due longest has the place that no range which is due could have, and one that is due keeps it.
@Test func aPartHasThePlaceThatNoRangeThatIsDueCouldHave() {
  let parts = [waits("x", part: 20), waits("y", part: 10)]
  let run = ReviewsUnderWay()
  #expect(run.whatBegins(of: parts, places: places(1), at: time(25)) == [turn("y", .part(.linux))])
  #expect(run.whatBegins(of: parts, places: places(1), at: time(9)) == [])
  let withARange = parts + [waits("z", range: 24)]
  #expect(
    run.whatBegins(of: withARange, places: places(1), at: time(25)) == [turn("z", .range(.linux))])
  #expect(
    run.whatBegins(of: withARange, places: places(2), at: time(25))
      == [turn("z", .range(.linux)), turn("y", .part(.linux))])
  // the range of a repository under way waits for that review and not for a place
  let busy = ReviewsUnderWay([turn("z", .range(.linux))])
  #expect(
    busy.whatBegins(of: withARange, places: places(2), at: time(25)) == [turn("y", .part(.linux))])
  // and one that waits for the place of another reviewer has its repository to itself
  var awaited = waits("x", part: 10)
  awaited.ranges[RangeKey(reviewer: "other", system: .linux)] = RangeThatWaits(
    due: time(20), startsNoReviewer: false)
  let taken = ReviewsUnderWay([turn("z", .range(.linux), by: "other")])
  #expect(
    taken.whatBegins(
      of: [awaited], places: places(1) + places(1, of: "other"), at: time(25)) == [])
  // and in its own repository a range that waits its day holds no part back
  #expect(
    run.whatBegins(of: [waits("x", range: 90, part: 20)], places: places(1), at: time(25))
      == [turn("x", .part(.linux))])
}

/// A reviewer whose quota is spent begins nothing for an hour, whatever of its own ends meanwhile, and the other goes on. Then
/// one review alone is tried, that of the range due longest: once it has ended the places are free again, and where the quota
/// is still spent another hour begins.
@Test func aReviewerWhoseQuotaIsSpentBeginsNothingForAnHour() {
  let waiting = [
    waits("x", range: 20), waits("z", range: 10), waits("v", for: ["other"], range: 10),
  ]
  let both = places(3) + places(1, of: "other")
  let (own, before) = (turn("y", .range(.linux)), turn("w", .range(.linux)))
  let ofTheOther = turn("v", .range(.linux), by: "other")
  for spent in [EndOfATurn.quotaSpent, .answered(.quotaSpent)] {
    var run = ReviewsUnderWay([own, before])
    run.end(own, as: spent, at: time(25))
    #expect(run.whatBegins(of: waiting, places: both, at: time(25)) == [ofTheOther])
    run.end(before, as: .done, at: time(30))
    run.begin(ofTheOther)
    #expect(run.whatBegins(of: waiting, places: both, at: time(24 + quotaRest)) == [])
    let tried = turn("z", .range(.linux))
    #expect(run.whatBegins(of: waiting, places: both, at: time(25 + quotaRest)) == [tried])
    run.begin(tried)
    #expect(run.whatBegins(of: waiting, places: both, at: time(26 + quotaRest)) == [])
    var stillSpent = run
    stillSpent.end(tried, as: .quotaSpent, at: time(30 + quotaRest))
    #expect(stillSpent.whatBegins(of: waiting, places: both, at: time(29 + 2 * quotaRest)) == [])
    #expect(
      stillSpent.whatBegins(of: waiting, places: both, at: time(30 + 2 * quotaRest)) == [tried])
    run.end(tried, as: .done, at: time(30 + quotaRest))
    #expect(
      run.whatBegins(of: waiting, places: both, at: time(30 + quotaRest))
        == [tried, turn("x", .range(.linux))])
  }
}

/// No reviewer holds back another: not by how long its reviews take, with every place of it taken by some that never end, nor
/// by its spent quota, nor by its place in the file, nor by its number of commits, by which its ranges come due sooner or later
/// than another's. Each range of a third is begun at the look at which it is due, though the others wait for the same
/// repositories since long before.
@Test func aSlowReviewerAndOneOfASpentQuotaHoldBackNoOther() {
  let repositories = ["x", "y", "z"]
  let all = places(2, of: "slow") + places(3, of: "spent") + places(3, of: "third")
  // of the same commits the slow one has its short ranges due at once, and the third its longer ones later, each at its time
  let waiting = repositories.enumerated().map { at, repository in
    var one = waits(repository, for: ["slow", "spent"], range: 1)
    one.ranges[RangeKey(reviewer: "third", system: .linux)] = RangeThatWaits(
      due: time(Double(100 * (at + 1))), startsNoReviewer: false)
    return one
  }
  let asked = turn("w", .range(.linux), by: "spent")
  var run = ReviewsUnderWay([
    turn("u", .range(.linux), by: "slow"), turn("v", .range(.linux), by: "slow"), asked,
  ])
  run.end(asked, as: .quotaSpent, at: time(50))
  #expect(run.whatBegins(of: waiting, places: all, at: time(99)) == [])
  for (at, repository) in repositories.enumerated() {
    let own = turn(repository, .range(.linux), by: "third")
    #expect(run.whatBegins(of: waiting, places: all, at: time(Double(100 * (at + 1)))) == [own])
    run.begin(own)
  }
  #expect(run.placesTaken(by: "slow") == 2)
  #expect(run.placesTaken(by: "third") == 3)
}

private let behind = "the work of this machine's reviewers is behind by "

/// What an error ended is begun again in the same run, as that goes on for days: after an hour where no reviewer was started,
/// and after a day where a review was made and its end is on origin nowhere. The rest goes on meanwhile. One whose end is on
/// origin is begun by what the next look says of it.
@Test func whatAnErrorEndedIsBegunAgainInTheRunOnceItsTimeHasCome() {
  let plan = ReviewTurn.Kind.plan(commit: "a")
  let hour: TimeInterval = 60 * 60
  for (end, rest) in [(EndOfATurn.notBegun, hour), (.notNoted, 24 * hour)] {
    for (kind, waiting) in [
      (ReviewTurn.Kind.range(.linux), waits("x", range: 10)), (.part(.linux), waits("x", part: 10)),
      (plan, waits("x", plans: ["a"])),
    ] {
      let own = turn("x", kind)
      var run = ReviewsUnderWay()
      run.see([waiting])
      run.begin(own)
      run.end(own, as: end, at: time(25))
      let all = [waiting, waits("y", range: 20)]
      #expect(
        run.whatBegins(of: all, places: places(2), at: time(24 + rest)) == [
          turn("y", .range(.linux))
        ],
        "\(kind), \(end)")
      #expect(
        run.whatBegins(of: [waiting], places: places(2), at: time(25 + rest)) == [own],
        "\(kind), \(end)")
      // and once it has begun nothing of the error is left
      run.begin(own)
      run.end(own, as: .done, at: time(26 + rest))
      #expect(
        run.howFarBehind(places(1), waiting: [], at: time(26 + rest)) == "\(behind)nothing")
    }
  }
  for end in [EndOfATurn.failed, .done, .failedOnceNoted] {
    let own = turn("x", .range(.linux))
    var run = ReviewsUnderWay([own])
    run.end(own, as: end, at: time(25))
    #expect(
      run.whatBegins(of: [waits("x", range: 10)], places: places(1), at: time(25)) == [own],
      "\(end)")
  }
}

/// A review of a range that was made and whose end is on origin nowhere may have it there by the next fetch: no other reviewer
/// makes it again before its day is over. Where none was started another does at once.
@Test func aRangeWhoseEndIsLostWaitsForEachReviewer() {
  let waiting = [waits("x", for: bothOfThem, range: 10)]
  let both = places(1) + places(1, of: "other")
  let (own, ofTheOther) = (turn("x", .range(.linux)), turn("x", .range(.linux), by: "other"))
  for (end, begun) in [
    (EndOfATurn.notNoted, []), (.noEndCame, []), (.notBegun, [ofTheOther]),
    (.nothingStarted, [ofTheOther]), (.falseEnd, [ofTheOther]),
  ] {
    var run = ReviewsUnderWay([own])
    run.end(own, as: end, at: time(25))
    #expect(run.whatBegins(of: waiting, places: both, at: time(26)) == begun, "\(end)")
  }
}

/// An error on a plan leaves the repository's range its turn, and one on the range the plan its.
@Test func anErrorOnAPlanAndOneOnARangeEachHaveATimeOfTheirOwn() {
  let waiting = [waits("x", plans: ["a"], range: 10)]
  let (plan, range) = (turn("x", .plan(commit: "a")), turn("x", .range(.linux)))
  for (own, other) in [(plan, range), (range, plan)] {
    var run = ReviewsUnderWay()
    run.see(waiting)
    run.begin(own)
    run.end(own, as: .notBegun, at: time(25))
    #expect(run.whatBegins(of: waiting, places: places(1), at: time(26)) == [other])
  }
}

/// The review that asks whether the quota is back met an error before it asked: the next one asks, and alone.
@Test func anErrorBeforeTheReviewerWasAskedSaysNothingOfItsQuota() {
  let waiting = [waits("x", range: 10), waits("y", range: 20), waits("z", range: 30)]
  let (own, tried) = (turn("w", .range(.linux)), turn("x", .range(.linux)))
  var run = ReviewsUnderWay([own])
  run.end(own, as: .quotaSpent, at: time(25))
  run.begin(tried)
  run.end(tried, as: .notBegun, at: time(26 + quotaRest))
  #expect(
    run.whatBegins(of: waiting, places: places(3), at: time(27 + quotaRest))
      == [turn("y", .range(.linux))])
}

/// A command that gave no end of a review is given nothing of that repository until its pause is over, whatever waits there, and
/// what it was given may go on, so nobody else has that either; the rest goes on. After the pause another reviewer comes
/// first, as this one may never answer. It fails nothing, and answers no plan.
@Test func aCommandThatGaveNoEndIsLeftAloneWithTheRepositoryForItsPause() {
  let plan = ReviewTurn.Kind.plan(commit: "a")
  let all = [
    waits("x", for: bothOfThem, plans: ["a"], range: 10, part: 10), waits("y", range: 20),
  ]
  let both = places(3) + places(1, of: "other")
  let pause = TimeInterval(lookAgainAfter)
  for kind in [ReviewTurn.Kind.range(.linux), .part(.linux), plan] {
    let own = turn("x", kind)
    var run = ReviewsUnderWay()
    run.see(all)
    run.begin(own)
    run.end(own, as: .noEndCame, at: time(25))
    let left: ReviewTurn.Kind = kind == plan ? .range(.linux) : plan
    #expect(
      Set(run.whatBegins(of: all, places: both, at: time(24 + pause)).map(\.clone)) == ["/x", "/y"])
    #expect(
      run.whatBegins(of: [all[0]], places: both, at: time(24 + pause))
        == [turn("x", left, by: "other")], "\(kind)")
    #expect(
      run.whatBegins(of: [all[0]], places: both, at: time(25 + pause)).first
        == turn("x", plan, by: "other"), "\(kind)")
    #expect(
      run.whatBegins(of: [all[0]], places: places(1), at: time(25 + pause)) == [turn("x", plan)],
      "\(kind)")
    #expect(run.plansLeftUnnoted() == [], "\(kind)")
    let until = reviewTimeFormat().string(from: time(25 + pause))
    let one = kind == plan ? "the plan a" : "a range or a part"
    #expect(
      run.howFarBehind(places(1), waiting: [], at: time(25))
        == "\(behind)nothing; nobody is given \(one) of x before \(until), as the command of fake gave no end of a review, "
        + "which may go on; fake: it is not given anything for Linux of x before \(until), as its command gave no end of a review, "
        + "which may go on", "\(kind)")
    #expect(
      run.howFarBehind(both, waiting: [], at: time(25)).contains(
        ", it comes after the others in x, until a review by it there comes to a known end"),
      "\(kind)")
  }
  // the plan is still to be answered by it: what the other did not finish waits
  var run = ReviewsUnderWay()
  run.see(all)
  run.begin(turn("x", plan))
  run.end(turn("x", plan), as: .noEndCame, at: time(25))
  run.begin(turn("x", plan, by: "other"))
  run.end(turn("x", plan, by: "other"), as: .answered(.quotaSpent), at: time(26))
  #expect(run.plansAnswered(by: bothOfThem) == [])
}

/// `run` as the next one begins at `now`, which knows of it what it keeps alone, by its way through the file.
private func theNextRun(after run: ReviewsUnderWay, at now: Date) throws -> ReviewsUnderWay {
  try inFolder { home in
    try run.toKeep(of: "x", among: bothOfThem, at: now).write(of: "x", home: home)
    var next = ReviewsUnderWay()
    next.take(try PausesOfARepository(of: "x", home: home), of: "x")
    return next
  }
}

/// Where a command gave no end of a range or a part, or a false one, and the run ends, the next one goes by the same pause and
/// the same order: after no end nobody has it before the pause is over, after a false one all but that entry have it at once,
/// and in both that entry comes last from then on. What it keeps is gone with the pause, once a review by it came to an end.
@Test(arguments: [EndOfATurn.noEndCame, .falseEnd])
func whatACommandGaveNoTrueEndOfIsPausedInTheNextRunToo(end: EndOfATurn) throws {
  let waiting = [waits("x", for: bothOfThem, range: 10, part: 10)]
  let (fake, other) = (places(1), places(1, of: "other"))
  let pause = end == .falseEnd ? rangeWait : TimeInterval(lookAgainAfter)
  for kind in [ReviewTurn.Kind.range(.linux), .part(.linux)] {
    let own = turn("x", kind)
    var run = ReviewsUnderWay([own])
    run.end(own, as: end, at: time(25))
    for run in [run, try theNextRun(after: run, at: time(26))] {
      #expect(run.whatBegins(of: waiting, places: fake, at: time(24 + pause)) == [])
      #expect(
        run.whatBegins(of: waiting, places: fake + other, at: time(26))
          == (end == .falseEnd ? [turn("x", .range(.linux), by: "other")] : []))
      #expect(
        run.whatBegins(of: waiting, places: fake + other, at: time(25 + pause))
          == [turn("x", .range(.linux), by: "other")])
      let until = reviewTimeFormat().string(from: time(25 + pause))
      #expect(
        run.howFarBehind(fake + other, waiting: [], at: time(26)).contains("before \(until), as "))
    }
    var next = try theNextRun(after: run, at: time(25 + pause))
    #expect(next.toKeep(of: "x", among: bothOfThem, at: time(25 + pause)).last == ["fake"])
    // nor does one count that the machine's file gives no more
    #expect(next.toKeep(of: "x", among: ["other"], at: time(25 + pause)).isEmpty)
    #expect(
      next.whatBegins(of: waiting, places: fake, at: time(25 + pause)) == [
        turn("x", .range(.linux))
      ])
    next.begin(turn("x", .range(.linux)))
    next.end(turn("x", .range(.linux)), as: .failed, at: time(26 + pause))
    #expect(next.toKeep(of: "x", among: bothOfThem, at: time(26 + pause)).isEmpty)
    #expect(
      next.whatBegins(of: waiting, places: fake + other, at: time(26 + pause))
        == [turn("x", .range(.linux))])
  }
}

/// A plan alike: after no end nobody reads it before the pause is over, and after a false one another does at once.
@Test(arguments: [EndOfATurn.noEndCame, .falseEnd])
func aPlanThatACommandGaveNoTrueEndOfIsPausedInTheNextRunToo(end: EndOfATurn) throws {
  let waiting = [waits("x", for: bothOfThem, plans: ["a"])]
  let plan = ReviewTurn.Kind.plan(commit: "a")
  let both = places(1) + places(1, of: "other")
  var run = ReviewsUnderWay()
  run.see(waiting)
  run.begin(turn("x", plan))
  run.end(turn("x", plan), as: end, at: time(25))
  var next = try theNextRun(after: run, at: time(26))
  next.see(waiting)
  let ofTheOther = [turn("x", plan, by: "other")]
  #expect(
    next.whatBegins(of: waiting, places: both, at: time(26)) == (end == .falseEnd ? ofTheOther : [])
  )
  #expect(next.whatBegins(of: waiting, places: places(1), at: time(26)) == [])
  #expect(
    next.whatBegins(of: waiting, places: both, at: time(25 + TimeInterval(lookAgainAfter)))
      == ofTheOther)
}

/// An error, and a command that had nothing started, leave nothing for the next run, and with nothing to keep there is no file.
@Test func whatLeftNoReviewUnderWayIsKeptForNoOtherRun() throws {
  for end in [EndOfATurn.notBegun, .notNoted, .nothingStarted, .quotaSpent, .done] {
    let own = turn("x", .range(.linux))
    var run = ReviewsUnderWay([own])
    run.end(own, as: end, at: time(25))
    #expect(run.toKeep(of: "x", among: bothOfThem, at: time(25)).isEmpty, "\(end)")
  }
  try inFolder { home in
    let file = PausesOfARepository.file(of: "x", home: home)
    try PausesOfARepository(last: ["fake"]).write(of: "x", home: home)
    #expect(FileManager.default.fileExists(atPath: file))
    try PausesOfARepository().write(of: "x", home: home)
    #expect(!FileManager.default.fileExists(atPath: file))
    #expect(try PausesOfARepository(of: "x", home: home).isEmpty)
  }
}

/// The file may be gone by then, as by the rm that the refusal of one that cannot be read gives: nothing is to delete, and
/// nothing failed.
@Test func aFileOfPausesThatIsGoneAlreadyIsNoFailureOfItsDeletion() throws {
  try inFolder { home in
    try PausesOfARepository().write(of: "x", home: home)
    try PausesOfARepository(last: ["fake"]).write(of: "x", home: home)
    try FileManager.default.removeItem(atPath: PausesOfARepository.file(of: "x", home: home))
    try PausesOfARepository().write(of: "x", home: home)
  }
}

/// The next run goes on by what a file that stays says: it begins less than it could, and nothing beside another review.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may delete a file whatever the rights of its folder, so none is refused: run this test as another user"
  ))
func aFileOfPausesThatCannotBeDeletedIsToldWithWhatFollowsAndItsFix() throws {
  try inFolder { home in
    let file = PausesOfARepository.file(of: "x", home: home)
    try PausesOfARepository(last: ["fake"]).write(of: "x", home: home)
    let holding = folderHolding(file)
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: holding)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: holding)
    }
    let refused = #expect(throws: Refused.self) {
      try PausesOfARepository().write(of: "x", home: home)
    }
    let said = "\(String(describing: refused))"
    #expect(said.contains("\(file) could not be deleted: Permission denied"), "\(said)")
    #expect(said.contains("the next run still goes by what it says"), "\(said)")
    #expect(said.contains("rm "), "\(said)")
    #expect(!said.contains("beside one that goes on"), "\(said)")
  }
}

/// A reviewer whose review of a plan was given out and gave no end is waited for, though its quota is found spent by another
/// review or the file gives it no more: its review may go on. Once it is begun again it is as any other's.
@Test func whatMayGoOnHoldsTheNoteOfAPlanBackThoughItsReviewerRests() {
  let plan = ReviewTurn.Kind.plan(commit: "a")
  let (own, others, another) = (
    turn("x", plan), turn("x", plan, by: "other"), turn("y", .range(.linux), by: "other")
  )
  for (end, isWaitedFor) in [(EndOfATurn.noEndCame, true), (.notBegun, false)] {
    var run = ReviewsUnderWay()
    run.see([waits("x", for: bothOfThem, plans: ["a"])])
    for one in [own, others, another] { run.begin(one) }
    run.end(own, as: .quotaSpent, at: time(25))
    run.end(another, as: .quotaSpent, at: time(26))
    run.end(others, as: end, at: time(27))
    for reviewers in [["fake", "other"], ["fake"]] {
      #expect(run.plansAnswered(by: reviewers).isEmpty == isWaitedFor, "\(end) \(reviewers)")
    }
    run.begin(others)
    run.end(others, as: .done, at: time(28))
    #expect(run.plansAnswered(by: ["fake", "other"]).count == 1, "\(end)")
  }
}

/// A command that had nothing started leaves no review that may go on. Its reviewer is waited for while the machine's file has
/// it, as it is still to be asked, and once that has it no more the answers of the others are noted.
@Test func aCommandThatStartedNothingHoldsNoNoteOfAPlanBackOnceItsReviewerIsGone() {
  let plan = ReviewTurn.Kind.plan(commit: "a")
  let (own, others) = (turn("x", plan), turn("x", plan, by: "other"))
  var run = ReviewsUnderWay()
  run.see([waits("x", for: bothOfThem, plans: ["a"])])
  for one in [own, others] { run.begin(one) }
  run.end(own, as: .answered(.quotaSpent), at: time(25))
  run.end(others, as: .nothingStarted, at: time(26))
  #expect(run.plansAnswered(by: bothOfThem) == [])
  #expect(run.plansAnswered(by: ["fake"]).count == 1)
}

/// The review that asks whether the quota is back gave no end: the next one asks, and alone. One that did says that it is.
@Test func aReviewOfNoKnownEndSaysNothingOfTheQuotaThatItTries() {
  let waiting = [waits("x", range: 10), waits("y", range: 20), waits("z", range: 30)]
  let (own, tried) = (turn("w", .range(.linux)), turn("x", .range(.linux)))
  for (end, begun) in [
    (EndOfATurn.noEndCame, [turn("y", .range(.linux))]),
    (.failed, [tried, turn("y", .range(.linux))]),
  ] {
    var run = ReviewsUnderWay([own])
    run.end(own, as: .quotaSpent, at: time(25))
    run.begin(tried)
    run.end(tried, as: end, at: time(26 + quotaRest))
    #expect(
      run.whatBegins(of: waiting, places: places(2), at: time(27 + quotaRest)) == begun, "\(end)")
  }
}

/// What a command said of a plan's review is an answer where the review has an end on origin, or a spent quota, which alone is
/// noted here: a failure that is noted there is not noted a second time, and is the answer of its reviewer alone.
@Test(
  arguments: [
    (EndOfATurn.done, AnswerOnAPlan.finished), (.failed, .unfinishedAndNoted),
    (.answered(.unfinishedAndNoted), .unfinishedAndNoted), (.failedOnceNoted, .finished),
    (.quotaSpent, .quotaSpent), (.notNoted, .notNoted), (.notBegun, .notNoted),
    (.falseEnd, .notNoted), (.noEndCame, nil),
    (.nothingStarted, nil),
  ] as [(EndOfATurn, AnswerOnAPlan?)])
func anEndThatACommandGaveIsAnAnswerOnAPlan(end: EndOfATurn, answer: AnswerOnAPlan?) throws {
  let own = turn("x", .plan(commit: "a"))
  var run = ReviewsUnderWay()
  run.see([waits("x", plans: ["a"])])
  run.begin(own)
  run.end(own, as: end, at: time(25))
  #expect(run.plans.map { $0.answers["fake"] } == [answer])
  #expect(
    run.plansLeftUnnoted().map(\.leftToNote) == (end == .quotaSpent ? [["fake": .quotaSpent]] : []))
}

/// An answer on a plan that was to be noted with the others' and could not be is asked for again: after a day where the
/// review failed, and after an hour where a spent quota was all of it.
@Test func anAnswerThatCouldNotBeNotedIsAskedForAgain() throws {
  let waiting = [waits("x", for: bothOfThem, plans: ["a"])]
  let own = turn("x", .plan(commit: "a"))
  let ofTheOther = turn("x", .plan(commit: "a"), by: "other")
  for (answer, rest) in [
    (AnswerOnAPlan.failed(why: "it broke", told: "it broke"), rangeWait), (.quotaSpent, quotaRest),
  ] {
    var run = ReviewsUnderWay()
    run.see(waiting)
    for one in [own, ofTheOther] { run.begin(one) }
    run.end(own, as: .answered(answer), at: time(25))
    let failed = AnswerOnAPlan.failed(why: "it broke too", told: "it broke too")
    run.end(ofTheOther, as: .answered(failed), at: time(25))
    let plan = try #require(run.plansAnswered(by: ["fake", "other"]).first)
    run.setNoted(plan, but: ["fake"], at: time(25))
    #expect(run.plansAnswered(by: ["fake", "other"]) == [])
    #expect(run.whatBegins(of: waiting, places: places(1), at: time(24 + rest)) == [])
    #expect(run.whatBegins(of: waiting, places: places(1), at: time(25 + rest)) == [own])
    run.begin(own)
    run.end(own, as: .answered(answer), at: time(26 + rest))
    #expect(
      run.plansAnswered(by: ["fake", "other"]).map(\.leftToNote) == [["fake": answer]], "\(answer)")
  }
}

/// What did not finish of a plan is to be noted once no reviewer is left to ask, or one finished it, and once alone:
/// a spent quota noted before would let the work through while the next one still reads the plan.
@Test func aPlanIsToBeNotedOnceNoReviewerIsLeftToAsk() throws {
  let waiting = [waits("x", for: bothOfThem, plans: ["a"])]
  var run = ReviewsUnderWay()
  run.see(waiting)
  let (first, second) = (
    turn("x", .plan(commit: "a")), turn("x", .plan(commit: "a"), by: "other")
  )
  run.begin(first)
  run.begin(second)
  run.end(first, as: .answered(.quotaSpent), at: time(25))
  #expect(run.plansAnswered(by: ["fake", "other"]) == [])
  // a look while the other still answers lists it for both, as neither has a note
  run.see(waiting)
  run.end(second, as: .answered(.finished), at: time(25))
  let plan = try #require(run.plansAnswered(by: ["fake", "other"]).first)
  #expect(plan.answers == ["fake": .quotaSpent, "other": .finished])
  run.setNoted(plan, at: time(25))
  #expect(run.plansAnswered(by: ["fake", "other"]) == [])
}

/// Who is left to ask is what the last look says: a reviewer that the file gives since then is, and one that another machine had
/// read the plan is not.
@Test func whoIsLeftToAskIsWhatTheLastLookSays() {
  let own = turn("x", .plan(commit: "a"))
  var run = ReviewsUnderWay()
  run.see([waits("x", plans: ["a"])])
  run.begin(own)
  run.see([waits("x", for: bothOfThem, plans: ["a"])])
  run.end(own, as: .answered(.quotaSpent), at: time(25))
  #expect(run.plansAnswered(by: bothOfThem) == [])
  var unknown = waits("x")
  unknown.isKnown = false
  run.see([unknown])
  #expect(run.plansAnswered(by: bothOfThem) == [])
  run.see([waits("x")])
  #expect(run.plansAnswered(by: bothOfThem).map(\.commit) == ["a"])
}

/// A reviewer whose quota was spent on another review is waited for, within its rest and after it, as it is still to read the
/// plan: a spent quota that is noted before would let the work through unread. The run knows until when, and what it answers
/// once it is tried again has all of it noted. One that the machine's file gives no more is not waited for.
@Test(arguments: [
  EndOfATurn.answered(.quotaSpent), .answered(.failed(why: "it broke", told: "it broke")),
])
func aPlanWaitsForAReviewerWhoseQuotaAnotherReviewSpent(ofTheFirst: EndOfATurn) {
  let waiting = [waits("x", for: bothOfThem, plans: ["a"])]
  let elsewhere = turn("y", .range(.linux), by: "other")
  let own = turn("x", .plan(commit: "a"))
  let both = places(1) + places(1, of: "other")
  var run = ReviewsUnderWay([elsewhere])
  run.see(waiting)
  run.end(elsewhere, as: .quotaSpent, at: time(25))
  // the first is asked within the other's rest, or long after it
  for asked in [30, 25 + 5 * quotaRest] {
    var run = run
    #expect(run.whatBegins(of: waiting, places: both, at: time(asked)) == [own])
    run.begin(own)
    run.end(own, as: ofTheFirst, at: time(asked))
    #expect(run.plansAnswered(by: bothOfThem) == [])
    #expect(run.plansLeftUnnoted().map(\.commit) == ["a"])
    #expect(run.plansAnswered(by: ["fake"]).map(\.commit) == ["a"])
    let rests = run.restsWaitedFor(by: bothOfThem, at: time(asked))
    #expect(rests.map(\.reviewers) == (asked == 30 ? [["other"]] : []))
    #expect(rests.map(\.until) == (asked == 30 ? [time(25 + quotaRest)] : []))
    #expect(run.restsWaitedFor(by: ["fake"], at: time(asked)).isEmpty)
    let late = turn("x", .plan(commit: "a"), by: "other")
    let then = time(max(asked, 25 + quotaRest))
    #expect(run.whatBegins(of: waiting, places: both, at: then) == [late])
    run.begin(late)
    #expect(run.plansAnswered(by: bothOfThem) == [])
    run.end(late, as: .answered(.quotaSpent), at: then)
    #expect(run.plansAnswered(by: bothOfThem).map { $0.leftToNote.keys.sorted() } == [bothOfThem])
    #expect(run.restsWaitedFor(by: bothOfThem, at: then).isEmpty)
  }
}

/// How far the work is behind is one line for all reviewers, with every commit that waits, due or not, under way or not; and
/// after them what is read of paths and what could not be looked at, then each reviewer with its places and what bounds it.
@Test func howFarTheWorkIsBehindIsOneLineWithEachReviewerInIt() {
  func since(_ seconds: Double) -> String { reviewTimeFormat().string(from: time(seconds)) }
  var (x, y) = (waits("x", for: bothOfThem, range: 10), waits("y", for: bothOfThem, range: 90))
  (x.behind, y.behind) = (
    CommitsBehind(commits: 170, since: time(7)), CommitsBehind(commits: 3, since: time(5))
  )
  let both = places(1) + places(2, of: "other")
  func said(_ run: ReviewsUnderWay, _ waiting: [WhatWaits]) -> String {
    run.howFarBehind(both, waiting: waiting, at: time(25))
  }
  let commits = "\(behind)173 commits of 2 repositories, the oldest from \(since(5))"
  let free = "fake: 0 of 1 places taken; other: 0 of 2 places taken"
  #expect(said(ReviewsUnderWay(), [x, y]) == "\(commits); \(free)")
  let isTaken = "fake: 1 of 1 places taken; other: 0 of 2 places taken"
  #expect(said(ReviewsUnderWay([turn("x", .range(.linux))]), [x, y]) == "\(commits); \(isTaken)")
  // the other could have the range of x that is due, unless its places are taken too
  #expect(said(ReviewsUnderWay([turn("y", .range(.linux))]), [x, y]) == "\(commits); \(isTaken)")
  let full = ["y", "v", "w"].map { turn($0, .range(.linux), by: $0 == "y" ? "fake" : "other") }
  #expect(
    said(ReviewsUnderWay(full), [x, y])
      == "\(commits); fake: 1 of 1 places taken; other: 2 of 2 places taken; a range is due and no place is free: "
      + "\"at-once\" in the machine's file is what bounds it")
  var spent = ReviewsUnderWay([turn("x", .range(.linux))])
  spent.end(turn("x", .range(.linux)), as: .quotaSpent, at: time(25))
  #expect(
    said(spent, [x, y])
      == "\(commits); fake: 0 of 1 places taken, its quota is spent, and it is tried again at \(since(25 + quotaRest)), "
      + "or by the next run where that begins before; other: 0 of 2 places taken")
  #expect(said(ReviewsUnderWay(), [waits("x")]) == "\(behind)nothing")
  var afterErrors = ReviewsUnderWay([turn("x", .range(.linux)), turn("y", .range(.linux))])
  afterErrors.end(turn("x", .range(.linux)), as: .notBegun, at: time(20))
  afterErrors.end(turn("y", .range(.linux)), as: .notNoted, at: time(21))
  func waitAfterAnError(until: Double) -> String {
    "1 repositories wait after an error, which was said as it came, until \(since(until)) at the latest, or for the next "
      + "run where that begins before"
  }
  #expect(
    said(afterErrors, [x, y])
      == "\(commits); \(waitAfterAnError(until: 21 + rangeWait)); fake: 0 of 1 places taken, "
      + "\(waitAfterAnError(until: 20 + quotaRest)); other: 0 of 2 places taken")
  var parts = waits("w", part: 90)
  parts.openParts = 2
  let saidOfParts = "2 open parts of paths that are read whole"
  #expect(said(ReviewsUnderWay(), [parts]) == "\(behind)\(saidOfParts); \(free)")
  #expect(said(ReviewsUnderWay(), [x, y, parts]) == "\(commits); and by \(saidOfParts); \(free)")
  var unknown = waits("v")
  unknown.isKnown = false
  #expect(
    said(ReviewsUnderWay(), [unknown])
      == "\(behind)nothing; 1 clones could not be looked at, as said above")
}

/// A repository whose range each reviewer failed waits its day for one of them, and the line says so, so that nobody finds it
/// silent; while one has not failed it is said to wait for nothing.
@Test func aRepositoryThatEachReviewerFailedIsSaidToWait() {
  var one = waits("x")
  one.behind = CommitsBehind(commits: 1, since: time(5))
  one.ranges = [
    RangeKey(reviewer: "fake", system: .linux): RangeThatWaits(
      due: time(90), startsNoReviewer: false, hasFailed: true),
    RangeKey(reviewer: "other", system: .linux): RangeThatWaits(
      due: time(80), startsNoReviewer: false, hasFailed: true),
  ]
  func said() -> String {
    ReviewsUnderWay().howFarBehind(
      places(1) + places(1, of: "other"), waiting: [one], at: time(25))
  }
  let until = reviewTimeFormat().string(from: time(80))
  #expect(
    said().contains(
      "; x waits until \(until), as the review of its next range failed by each reviewer: one-gate review findings there names "
        + "each failure; "), "\(said())")
  one.ranges[RangeKey(reviewer: "other", system: .linux)] = RangeThatWaits(
    due: time(80), startsNoReviewer: false)
  #expect(!said().contains("x waits"), "\(said())")
  // one that needs a host which the repository closes has no range, and is no reason to say nothing
  one.ranges[RangeKey(reviewer: "other", system: .linux)] = nil
  let ofTheOne = reviewTimeFormat().string(from: time(90))
  #expect(said().contains("; x waits until \(ofTheOne), as the review of its next"), "\(said())")
  one.ranges = [:]
  #expect(!said().contains("x waits"), "\(said())")
}

/// A repository of which a range waits on both systems for `fake`.
private func waitsOnBoth(_ repository: String, plans: [String] = []) -> WhatWaits {
  var both = waits(repository, plans: plans, range: 10)
  both.ranges.merge(waits(repository, on: .macOS, range: 10).ranges) { own, _ in own }
  return both
}

/// The two reviews of one repository's range share no lock and no machine, so they are had beside one another.
@Test func bothSystemsOfARepositoryAreReviewedAtOnce() {
  let waiting = [waitsOnBoth("x")]
  let (linux, macOS) = (turn("x", .range(.linux)), turn("x", .range(.macOS)))
  #expect(
    ReviewsUnderWay().whatBegins(of: waiting, places: places(2), at: time(25)) == [linux, macOS])
  #expect(ReviewsUnderWay().whatBegins(of: waiting, places: places(1), at: time(25)) == [linux])
  for (own, other) in [(linux, macOS), (macOS, linux)] {
    #expect(
      ReviewsUnderWay([own]).whatBegins(of: waiting, places: places(2), at: time(25)) == [other])
  }
}

/// No machine of macOS's that is free, or a review there of no known end, says nothing of Linux's, whose ranges and plans go
/// on; what is paused goes to the next run as macOS's alone.
@Test(arguments: [EndOfATurn.nothingStarted, .noEndCame])
func whatMacOSsMachineGaveNoEndOfPausesMacOSAlone(end: EndOfATurn) throws {
  let waiting = [waitsOnBoth("x", plans: ["a"])]
  let macOS = turn("x", .range(.macOS))
  let ofLinux = [turn("x", .plan(commit: "a")), turn("x", .range(.linux))]
  var run = ReviewsUnderWay([macOS])
  run.end(macOS, as: end, at: time(25))
  func begun(_ run: ReviewsUnderWay, at asked: Double) -> [ReviewTurn] {
    run.whatBegins(of: waiting, places: places(3), at: time(asked))
  }
  let over = 25 + Double(lookAgainAfter)
  #expect(!begun(run, at: 26).isEmpty)
  #expect(begun(run, at: 26).allSatisfy(ofLinux.contains))
  #expect(begun(run, at: over).contains(macOS))
  // what is not kept by a plan is Linux's range
  run.begin(ofLinux[0])
  run.end(ofLinux[0], as: .done, at: time(26))
  let ranges = [waitsOnBoth("x")]
  #expect(run.whatBegins(of: ranges, places: places(3), at: time(26)) == [ofLinux[1]])
  let next = try theNextRun(after: run, at: time(26))
  #expect(
    next.whatBegins(of: ranges, places: places(3), at: time(26))
      == (end == .noEndCame ? [ofLinux[1]] : [ofLinux[1], macOS]))
}

/// The pauses of both systems are read back as they were written, those of Linux by the names that the files had before
/// macOS's were any.
@Test func thePausesOfEachSystemAreReadBack() throws {
  let pauses = GateSystem.allCases.map { system in
    PausesOfARepository.Kept(
      what: .rangesAndParts(system), isForAll: system == .linux,
      pause: Pause(until: time(90), by: "fake", cause: .noEndCame))
  }
  let kept = PausesOfARepository(pauses: pauses, last: ["fake"], lastOnMacOS: ["other"])
  try inFolder { home in
    try kept.write(of: "x", home: home)
    let read = try PausesOfARepository(of: "x", home: home)
    #expect(read == kept)
    #expect(read.lastOnMacOS == ["other"])
    let text = try String(
      contentsOfFile: PausesOfARepository.file(of: "x", home: home), encoding: .utf8)
    for what in ["ranges and parts", "ranges and parts macos"] {
      #expect(text.contains("\"what\" : \"\(what)\""), "\(text)")
    }
    // one of before has nothing of macOS's, and is written as it was
    try PausesOfARepository(pauses: [pauses[0]], last: ["fake"]).write(of: "x", home: home)
    let before = try String(
      contentsOfFile: PausesOfARepository.file(of: "x", home: home), encoding: .utf8)
    #expect(!before.lowercased().contains("macos"), "\(before)")
    #expect(try PausesOfARepository(of: "x", home: home).lastOnMacOS == nil)
  }
}
