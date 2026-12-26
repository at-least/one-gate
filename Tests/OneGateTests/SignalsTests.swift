import OneGateFixtures
import Testing

@testable import OneGateSteps

/// What was killed has a time of the library's own to be over, so no number of seconds is told of it.
@Test func aProgramThatStillRunsThoughItWasKilledIsLeftWithNoSecondsTold() {
  let said = saidOfTheEnd(
    of: "sleep 900 (process 7", number: 7, isKilled: true, timeToEnd: .seconds(50),
    leaving: MayStillRun(program: 7, groups: [.init(number: 7)]))
  #expect(said.ended == nil)
  #expect(
    said.left
      == "sleep 900 (process 7, which still runs, or another process of its group, though it was killed)"
  )
}

/// The library gives all that may still run as one value.
@Test(arguments: [
  MayStillRun(program: 7, groups: [.init(number: 8)]),
  MayStillRun(program: 7, notKnown: .init(why: "no file was left to open")),
  MayStillRun(program: 7, isEndTakenElsewhere: true),
])
func whatElseStillRunsBesideAProgramThatWasKilledIsLeftToo(others: MayStillRun) {
  var all = others
  all.groups.insert(.init(number: 7), at: 0)
  let said = saidOfTheEnd(
    of: "sh -c x (process 7", number: 7, isKilled: true, timeToEnd: .seconds(10), leaving: all)
  #expect(said.ended == nil)
  #expect(
    said.left
      == "sh -c x (process 7, which still runs, or another process of its group, though it was killed). \(others)"
  )
}

@Test func aProgramThatIsOverIsEndedAndSaidToBeKilledAfterTheTimeItHad() {
  let asked = saidOfTheEnd(
    of: "sleep 900 (process 7", number: 7, isKilled: false, timeToEnd: .seconds(10), leaving: nil)
  #expect(asked.ended == "sleep 900 (process 7)")
  #expect(asked.left == nil)
  let killed = saidOfTheEnd(
    of: "sleep 900 (process 7", number: 7, isKilled: true, timeToEnd: .seconds(10), leaving: nil)
  #expect(killed.ended == "sleep 900 (process 7, killed as it still ran 10 s after)")
  #expect(killed.left == nil)
}

/// The program itself is over then: what may run on is what it had started.
@Test func whatAProgramHadStartedAndMayStillRunIsLeftWithItsCause() {
  let left = MayStillRun(program: 7, notKnown: .init(why: "no file was left to open"))
  let said = saidOfTheEnd(
    of: "sh -c x (process 7", number: 7, isKilled: false, timeToEnd: .seconds(10), leaving: left)
  #expect(said.ended == "sh -c x (process 7)")
  #expect(said.left == "what may still run of sh -c x (process 7): \(left)")
}

/// How it ended is not known then, so it is not said to be ended.
@Test func aProgramWhoseEndWasTakenElsewhereIsNotSaidToBeEnded() {
  let left = MayStillRun(program: 7, isEndTakenElsewhere: true)
  let said = saidOfTheEnd(
    of: "sh -c x (process 7", number: 7, isKilled: false, timeToEnd: .seconds(10), leaving: left)
  #expect(said.ended == nil)
  #expect(said.left == "what may still run of sh -c x (process 7): \(left)")
}
