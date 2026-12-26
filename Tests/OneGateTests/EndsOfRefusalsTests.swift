import Testing

@testable import OneGateSteps

/// The end of a start that is refused though its program ran may be exit status 0, which is no answer of the program's: taken for
/// its no, a ref that is there would be told as one that is not.
@Test(arguments: [
  (End.exited(1), true), (.exited(128), true), (.exited(0), false), (.signaled(9), false),
  (.stoppedByThisProcess(Stop(after: .seconds(1), isKilled: false)), false), (nil, false),
])
func aProgramSaysNoByAnotherStatusThan0Alone(end: End?, saysNo: Bool) {
  #expect(Refused("why", end: end).isOfTheProgramItself == saysNo)
}

@Test func howAProgramEndedIsKnownWhereThatIsNotWhyItsAnswerIsNotGiven() throws {
  let tooLong = try #require(
    throws: Refused.self,
    performing: { try attemptInOneLog(["sh", "-c", "echo 12345; exit 3"], outputUpTo: 4) })
  #expect(howTheProgramEnded(whichGaveNoAnswerFor: tooLong) != nil, "\(tooLong)")
  let failed = try #require(throws: Refused.self, performing: { try answer(["false"]) })
  #expect(howTheProgramEnded(whichGaveNoAnswerFor: failed) == .exited(1))
  let notStarted = try #require(throws: Refused.self, performing: { try answer(["/none/a"]) })
  #expect(howTheProgramEnded(whichGaveNoAnswerFor: notStarted) == nil)
}
