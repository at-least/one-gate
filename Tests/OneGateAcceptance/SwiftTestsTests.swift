import Foundation
import OneGate
import OneGateFixtures
import Testing

@Test func aSwiftTestRunPassesOnlyWithOneRunOfEachCount() {
  let output = """
    ✔ Test run with 3 tests in 0 suites passed after 0.1 seconds.
    ✔ Test run with 5 tests in 1 suite passed after 0.2 seconds.
    """
  #expect(swiftTestsPassed(output, counts: [5, 3]))
  #expect(!swiftTestsPassed(output, counts: [3]))
  #expect(!swiftTestsPassed(output, counts: []))
  #expect(!swiftTestsPassed(output + "\n✔ Test run with 0 tests passed", counts: [5, 3]))
}

@Test func oneRunCannotStandForTwoTargetsOfOneCount() {
  let output = "✔ Test run with 3 tests in 0 suites passed after 0.1 seconds."
  #expect(!swiftTestsPassed(output, counts: [3, 3]))
}

@Test func oneRunOfEveryTargetsTestsPasses() {
  let output = "✔ Test run with 8 tests in 0 suites passed after 0.1 seconds."
  #expect(swiftTestsPassed(output, counts: [5, 3]))
  #expect(!swiftTestsPassed(output, counts: [5, 2]))
  let short = #expect(throws: Refused.self) {
    try refuseSwiftTestsOtherThan(["A": 5, "B": 4], end: .exited(0), output: output, listed: [])
  }
  #expect(
    short?.description.hasSuffix(
      "no passed run held the tests of A 5, B 4, each target's in a run of its own or every target's, 9, in one: "
        + "build the tests again (swift build --build-tests) when they changed after they were counted, or the run "
        + "was another build's") == true)
}

@Test func noCountOrARunOfNoTestIsNoPass() {
  #expect(!swiftTestsPassed("", counts: []))
  // a test target that ran no test exits 0 too
  #expect(!swiftTestsPassed("✔ Test run with 0 tests passed after 0.001 seconds.", counts: [0]))
}

@Test func aRunThatFailedIsNoPass() {
  let output = "✘ Test run with 3 tests in 0 suites failed after 0.1 seconds with 1 issue."
  #expect(!swiftTestsPassed(output, counts: [3]))
}

@Test func aRefusedRunNamesTheTestsOfEachTargetAndTheRunsSeen() {
  let output = """
    ✔ Test run with 2 tests in 1 suite passed after 0.2 seconds.
    ✘ Test one() recorded an issue at OtherTests.swift:3:2: Expectation failed
    ✘ Test run with 1 test in 0 suites failed after 0.1 seconds with 1 issue.
    """
  let refused = #expect(throws: Refused.self) {
    try refuseSwiftTestsOtherThan(
      ["CountedTests": 2, "OtherTests": 1], end: .exited(1), output: output, listed: [])
  }
  #expect(
    refused.flatMap { afterTheFileNamed(in: $0.description) } == """
      ✔ Test run with 2 tests in 1 suite passed after 0.2 seconds.
      ✘ Test one() recorded an issue at OtherTests.swift:3:2: Expectation failed
      ✘ Test run with 1 test in 0 suites failed after 0.1 seconds with 1 issue.
      swift test ended with exit status 1: mend what failed, as each test target's tests were to run and pass, \
      CountedTests 2, OtherTests 1
      """)
}

@Test func aRunOfTheWrongCountIsRefusedThoughItPassed() {
  let output = "✔ Test run with 2 tests in 1 suite passed after 0.2 seconds."
  let extra = #expect(throws: Refused.self) {
    try refuseSwiftTestsOtherThan(
      ["CountedTests": 2], end: .exited(0), output: output + "\n" + output, listed: [])
  }
  #expect(
    extra?.description.hasSuffix(
      "runs of 2 tests match no test target counted: run the targets counted alone (swift test --filter)"
    ) == true)
  let failed = #expect(throws: Refused.self) {
    try refuseSwiftTestsOtherThan(
      ["CountedTests": 2], end: .exited(0),
      output: output
        + "\n✘ Test run with 1 test in 0 suites failed after 0.1 seconds with 1 issue.", listed: [])
  }
  #expect(
    failed?.description.hasSuffix(
      "ended with exit status 0 and a run failed: mend what failed, as each test target's tests were to run and pass, CountedTests 2"
    ) == true)
  #expect(throws: Never.self) {
    try refuseSwiftTestsOtherThan(["CountedTests": 2], end: .exited(0), output: output, listed: [])
  }
  // a run that crashed prints no count of its own
  #expect(throws: Refused.self) {
    try refuseSwiftTestsOtherThan(
      ["CountedTests": 2], end: .signaled(11), output: output, listed: [])
  }
}

@Test func aFailedRunBesideThePassedOnesIsNoPass() {
  let output = """
    ✔ Test run with 5 tests in 1 suite passed after 0.2 seconds.
    ✘ Test run with 3 tests in 1 suite failed after 0.1 seconds with 1 issue.
    """
  #expect(!swiftTestsPassed(output, counts: [5]))
}
