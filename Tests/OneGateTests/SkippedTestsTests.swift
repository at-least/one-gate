import Foundation
import Testing

@testable import OneGate
@testable import OneGateSteps

private func saidOfTheSkipped(in output: String) -> String {
  saidSkipped(swiftTestsSkipped(output), noReason: noReasonGiven)
}

/// Swift Testing writes a reason between quotes, with the quotes and the line ends it holds as they are.
@Test func theReasonsSwiftTestingGivesStandAfterTheNames() {
  #expect(
    saidOfTheSkipped(
      in: """
        ◇ Test run started.
        ➜ Suite S skipped: "one for all"
        ➜ Test one() skipped: "one for all"
        ➜ Test none() skipped.
        ➜ Test quotes() skipped: "say "no" to: "it""
        ➜ Test two(n:) skipped: "one for all"
        ➜ Test empty() skipped: ""
        ◇ Test passes() started.
        ✔ Test passes() passed after 0.001 seconds.
        """)
      == ", 5 of them skipped: one(), two(n:) (the reason given: one for all); none(), empty() (no reason was given); "
      + "quotes() (the reason given: say \"no\" to: \"it\")")
  #expect(saidOfTheSkipped(in: "✔ Test passes() passed after 0.001 seconds.") == "")
}

/// Its end is told by its quotes; where it cannot be told, what is said is not said to be the whole of it.
@Test func aReasonOfSeveralLinesIsSaidOnOne() {
  let mayGoOn = " … (its first line: it may go on in the lines printed after it)"
  #expect(
    swiftTestsSkipped(
      """
      ➜ Test lines() skipped: "it needs "docker"
        and "compose",
      started first"
      ➜ Test wide() skipped: "a screen 5" wide"
      ➜ Test cut() skipped: "one whose end is not there
      ✔ Test passes() passed after 0.001 seconds.
      a line that ends with a quote"
      """) == [
        SkippedTest(name: "lines()", reason: "it needs \"docker\" and \"compose\", started first"),
        SkippedTest(name: "wide()", reason: "a screen 5\" wide"),
        SkippedTest(name: "cut()", reason: "one whose end is not there\(mayGoOn)"),
      ])
}

/// A display name may hold the words a skip is told by.
@Test func aNameThatHoldsTheWordsOfASkipIsToldFromItsReason() {
  #expect(
    swiftTestsSkipped(
      """
      ➜ Test "a name skipped: "b"" skipped: "why"
      ➜ Test "ends (b) skipped" skipped: "it is skipped: "so""
      ✘ Test check() recorded an issue at T.swift:1:1: Expectation failed: read("➜ Test a() skipped.")
      """) == [
        SkippedTest(name: "\"a name skipped: \"b\"\"", reason: "why"),
        SkippedTest(name: "\"ends (b) skipped\"", reason: "it is skipped: \"so\""),
      ])
}

/// The first line of a reason may end as the line of a test that started, or of one that ended, does.
@Test func aSkipWhoseReasonReadsLikeAnotherLineIsOneAllTheSame() {
  let output = """
    ➜ Test started() skipped: "the server has not started.
    and will not"
    ➜ Test passed() skipped: "it passed after 0.500 seconds.
    and then hung"
    """
  #expect(
    swiftTestsSkipped(output) == [
      SkippedTest(name: "started()", reason: "the server has not started. and will not"),
      SkippedTest(name: "passed()", reason: "it passed after 0.500 seconds. and then hung"),
    ])
  #expect(testsStartedAndNotEnded(output) == [])
}

/// `Test.cancel` ends a test as one that is left out, after it started; the run counts it as passed.
@Test func aTestThatCancelledItselfIsOneSkippedAndHasEnded() {
  let output = """
    ◇ Test bare() started.
    ◇ Test why() started.
    ➜ Test bare() was cancelled after 0.001 seconds.
    ➜ Test why() was cancelled after 0.001 seconds: "no server"
    ◇ Test warned() started.
    ◇ Test known() started.
    ◇ Test "ends (b) with 1 issue: "z"" started.
    ➜ Test warned() was cancelled after 0.001 seconds with 1 warning.
    ➜ Test known() was cancelled after 0.001 seconds with 2 warnings and 1 known issue: "no "server""
    ➜ Test "ends (b) with 1 issue: "z"" was cancelled after 0.001 seconds with 1 known issue: "why"
    """
  #expect(
    swiftTestsSkipped(output) == [
      SkippedTest(name: "bare()", reason: nil),
      SkippedTest(name: "why()", reason: "no server"),
      SkippedTest(name: "warned()", reason: nil),
      SkippedTest(name: "known()", reason: "no \"server\""),
      SkippedTest(name: "\"ends (b) with 1 issue: \"z\"\"", reason: "why"),
    ])
  #expect(testsStartedAndNotEnded(output) == [])
}

/// Such a line is one that a test printed, as a package that has a test of XCTest's is refused before it runs; an
/// `xcodebuild-test` tells by one that its test has ended.
@Test func aLineOfXCTestsThatLeftATestOutEndsItAndIsNoSkipOfSwiftTests() {
  let output = """
    Test Case '-[App.Tests testA]' started.
    Test Case '-[App.Tests testA]' skipped (0.001 seconds).
    Test Case '-[App.Tests testB]' started.
    """
  #expect(testsStartedAndNotEnded(output) == ["-[App.Tests testB]"])
  #expect(swiftTestsSkipped(output) == [])
}
