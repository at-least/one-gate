import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// A gate that waits for its run in a container for the longest that the end of it may take has time to delete the container
/// then, and has ended within the time that is told, also where that deletion hangs.
@Test func aGateHasEndedInTheTimeToldWhereItsRunAndItsCleanupBothHang() throws {
  let theRun = try Running.mostTimeToEnd(endingWithin: timeARunInAContainerHasToEnd)
  let theDeletion = try #require(try timeForACleanup(.seconds(300), since: theRun))
  #expect(theDeletion >= .seconds(10))
  let itsEnd = try Running.mostTimeToEnd(endingWithin: timeACleanupHasToEnd)
  #expect(theRun + theDeletion + itsEnd + keptForTheLastLines <= graceOfAGate)
}

/// The longest end of a step's program where the gate runs in no container: the signal comes while `sample` reads the stacks
/// of one that hung (macOS), whose own end follows that of `sample`.
@Test func aSimulatorOfAStepThatHangsHasTimeToBeDeleted() throws {
  let theStep = try Running.mostTimeToEnd(endingWithin: Running.timeToEnd) * 2
  #expect(try #require(try timeForACleanup(.seconds(120), since: theStep)) >= .seconds(10))
}

/// Docker is not asked where a signal left no time for it.
@Test func aContainerThatIsLeftIsToldWithEachCauseForWhichItMayBe() {
  #expect(
    whatIsLeft(ofAContainer: "kite")
      == "the container kite, or docker does not answer, or there was no time left to ask docker: docker rm --force "
      + "--volumes kite")
}

@Test func aCleanupHasItsOwnBoundUntilASignalComes() throws {
  #expect(try timeForACleanup(.seconds(300), since: nil) == .seconds(300))
  #expect(try timeForACleanup(.seconds(5), since: .zero) == .seconds(5))
  #expect(try timeForACleanup(.seconds(5), since: graceOfAGate) == nil)
}
