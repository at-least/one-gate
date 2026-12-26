import OneGateFixtures
import Testing

@testable import OneGateSteps

@Test(
  arguments: [
    (
      150.04, 15,
      "this machine was too busy to tell, as its load over the last 5 minutes is 150.0 on 15 processors"
    ),
    (
      2.25, 15,
      "this machine was not too busy to tell, as its load over the last 5 minutes is 2.3 on 15 processors, so the program "
        + "asked hangs"
    ),
    (
      nil, 15,
      "whether this machine was too busy to tell is not known, as the system does not say its load"
    ),
  ] as [(Double?, Int, String)])
func aQuestionWithNoAnswerInItsTimeIsSaidToBeOfABusyMachineByItsLoadAlone(
  mean: Double?, processors: Int, said: String
) {
  let load = LoadOfTheMachine(mean: mean, processors: processors)
  #expect(saidOfTheLoad(where: .pastItsBound(of: 600), load: load) == "; \(said)")
  for end in [nil, .exited(0), .exited(1), .signaled(9)] as [End?] {
    #expect(saidOfTheLoad(where: end, load: load).isEmpty)
  }
}

@Test func theLoadOfThisMachineIsRead() throws {
  let load = LoadOfTheMachine.now
  #expect(try #require(load.mean) >= 0)
  #expect(load.processors > 0)
}

@Test func theRefusalOfAQuestionSaysTheLoadWhereItWasEndedAtItsBoundAlone() throws {
  let hung = #expect(throws: Refused.self) {
    try askingTheMachine { try answer(["sleep", "900"], stoppingAfter: .seconds(1)) }
  }
  #expect(hung?.end == .pastItsBound(of: 1))
  #expect(
    hung?.description.contains(" busy to tell, as its load over the last 5 minutes is ") == true,
    "\(String(describing: hung))")
  let ended = #expect(throws: Refused.self) { try askingTheMachine { try answer(["false"]) } }
  #expect(ended?.description == "false ended with exit status 1")
}
