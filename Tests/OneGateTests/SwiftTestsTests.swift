import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// How many tests of each target the list is read to hold.
private func testsByTarget(_ list: String) -> [String: Int] {
  Dictionary(listedSwiftTests(in: list).map { ($0.target, 1) }, uniquingKeysWith: +)
}

@Test func swiftTestListsTestsAreCountedByTarget() {
  let list = """
    Building for debugging...
    OneGateTests.aTreeThatPassed()
    OneGateTests.Suite/aTestInASuite()
    OtherTests.one(name:)
    warning: some line with spaces()
    """
  #expect(testsByTarget(list) == ["OneGateTests": 2, "OtherTests": 1])
}

@Test func aTestNamedWithARawIdentifierIsCounted() {
  // as swift test list printed it, Swift 6.4.3 on Linux, for @Test func `a test with spaces`() and two others
  let list = """
    ATests.Suite/inSuite()
    ATests.`a test with spaces`()
    ATests.plain()
    """
  #expect(testsByTarget(list) == ["ATests": 3])
}

@Test func aLineThatIsNotATestsDeclarationIsNotCounted() {
  // the lines a build prints around the list, an empty one, and a name with no "()" after it hold no count
  let list = """
    Building for debugging...

    OneGateTests.aTreeThatPassed
    some helper()
    """
  #expect(testsByTarget(list) == [:])
}

@Test func aTestNamedWithItsFileIsCounted() {
  // as swift test list printed two tests of one name, of a server's package, Swift 6.4.3 on Linux
  let list = """
    AcceptanceTests.noDataIsNeverAPass()/DeployTests.swift:261:2
    AcceptanceTests.Suite/inSuite()/SuiteTests.swift:12:4
    VerifyTests.noDataIsNeverAPass()/VerifyTests.swift:132:2
    VerifyTests.noDataIsNeverAPass()/Verify.swift
    """
  #expect(testsByTarget(list) == ["AcceptanceTests": 2, "VerifyTests": 1])
}

@Test func theTestsStartedAndNotEndedAreNamedInTheOrderTheyStarted() {
  let output = """
    ◇ Test run started.
    ◇ Suite Store started.
    ◇ Test hangs() started.
    ◇ Test "a display name" started.
    ◇ Test "a (b) c" started.
    ◇ Test "ends (b) skipped" started.
    ➜ Test "ends (b) skipped" skipped: "not here"
    ◇ Test passes() started.
    ◇ Test param(x:) started.
    ◇ Test skipped() started.
    ◇ Test inTwoTargets() started.
    ◇ Test inTwoTargets() started.
    ✔ Test passes() passed after 0.001 seconds.
    ✘ Test param(x:) recorded an issue with 1 argument x → 1 at A.swift:3:2: Expectation failed
    ✘ Test param(x:) failed after 0.002 seconds with 1 issue.
    ➜ Test skipped() skipped.
    ✔ Test inTwoTargets() passed after 0.001 seconds.
    Test Case 'XTests.testEnds' started at 2026-12-15 03:00:00.000
    Test Case 'XTests.testEnds' passed (0.001 seconds)
    Test Case '-[XTests.Other testCrashes]' started.
    """
  #expect(
    testsStartedAndNotEnded(output) == [
      "hangs()", "\"a display name\"", "\"a (b) c\"", "inTwoTargets()",
      "-[XTests.Other testCrashes]",
    ])
  let ended = output + "\n✔ Test run with 6 tests in 1 suite passed after 0.01 seconds."
  #expect(testsStartedAndNotEnded(ended).count == 5)
}

@Test func aRunThatDidNotEndWithZeroNamesTheTestsItStartedAndDidNotEnd() {
  let output =
    "◇ Test hangs() started.\n◇ Test ends() started.\n✔ Test ends() passed after 0.1 seconds."
  let refused = #expect(throws: Refused.self) {
    try refuseSwiftTestsOtherThan(["A": 2], end: .signaled(11), output: output, listed: [])
  }
  #expect(refused?.description.hasSuffix("\nthe tests started and not ended: hangs()") == true)
}

/// swift test's output ended in the middle of a line at its bound, and the test that hung was one it had not written of.
@Test func aRunEndedFromOutsideNamesTheTestsItsOutputDoesNotShowStarted() {
  let listed = listedSwiftTests(
    in:
      "ATests.One/ends()\nATests.One/cut(a:)\nBTests.ends()\nBTests.hangs()\nBTests.`a raw/name`()")
  let output = """
    ◇ Test ends() started.
    ✔ Test ends() passed after 0.1 seconds.
    ◇ Test cut(a:) started.
    ◇ Test case passing 1 argument a → 1 to cut(
    """
  let refused = #expect(throws: Refused.self) {
    try refuseSwiftTestsOtherThan(
      ["ATests": 2, "BTests": 3], end: .signaled(9), output: output, listed: listed)
  }
  let said = refused?.description ?? ""
  #expect(said.contains("\nthe tests started and not ended: cut(a:)\n"), "\(said)")
  #expect(
    said.contains(
      "does not show started, 3: BTests.ends(), BTests.hangs(), BTests.`a raw/name`(). "), "\(said)"
  )
}

@Test func aRunThatShowsEveryTestOrNoneNamesNoneThatDidNotStart() {
  let listed = listedSwiftTests(in: "ATests.One/ends()\nBTests.ends()")
  let both = "◇ Test ends() started.\n◇ Test ends() started."
  #expect(saidOfTestsNotStarted(both, listed: listed, end: .exited(1)) == "")
  #expect(saidOfTestsNotStarted("error: the build failed", listed: listed, end: .exited(1)) == "")
}

/// A run past its bound writes all it held before it is ended, so no line of it is lost.
@Test func onlyARunEndedFromOutsideIsSaidToHaveLostLines() {
  let listed = listedSwiftTests(in: "ATests.ends()\nATests.waits()")
  func said(_ end: End) -> String {
    saidOfTestsNotStarted("◇ Test ends() started.", listed: listed, end: end)
  }
  #expect(said(.signaled(9)).contains("the last of them are lost"))
  #expect(said(.pastItsBound(of: 5)).hasSuffix("does not show started, 1: ATests.waits()"))
}

@Test func aTestShownByItsDisplayNameIsSaidToBeAmongThoseNotStarted() {
  let listed = listedSwiftTests(in: "ATests.ends()\nATests.shown()\nATests.hangs()")
  let said = saidOfTestsNotStarted(
    "◇ Test ends() started.\n◇ Test \"a name\" started.", listed: listed, end: .signaled(9))
  #expect(said.contains("started, 2 (1 that started show a display name"), "\(said)")
}

/// Swift Testing's own lines of a test of arguments: each case has a start and no end, so the test's end is theirs.
@Test func aTestOfArgumentsThatEndedIsNotNamedAsOneThatDidNot() {
  let ran = """
    ◇ Test holds(line:) started.
    ◇ Test case passing 1 argument line → "a" to holds(line:) started.
    ◇ Test case passing 1 argument line → "b" to holds(line:) started.
    ◇ Test hangs(line:) started.
    ◇ Test case passing 1 argument line → "a" to hangs(line:) started.
    ◇ Test fails(_:) started.
    ◇ Test case passing 1 argument a → 1 to fails(_:) started.

    """
  let ended = """
    ✔ Test holds(line:) with 2 test cases passed after 0.001 seconds.
    ✘ Test fails(_:) with 1 test case failed after 0.001 seconds with 1 issue.
    """
  #expect(testsStartedAndNotEnded(ran + ended) == ["hangs(line:)"])
}

@Test func aParameterizedTestNamedWithItsFileIsCounted() {
  let list = """
    DemoTests.check(x:)/A.swift:2:2
    DemoTests.check(x:)/B.swift:2:2
    """
  #expect(testsByTarget(list) == ["DemoTests": 2])
}

@Test func aSuiteWhoseDisplayNameHasPunctuationBeforeTestIsNoTestLine() {
  #expect(testTime("✔ Suite \"API: Test Suite\" passed after 0.500 seconds."[...]) == nil)
  #expect(
    testTime("✘ Suite \"A - Test Suite\" failed after 0.500 seconds with 1 issue."[...]) == nil)
  #expect(testsStartedAndNotEnded("◇ Suite \"API: Test Suite\" started.") == [])
}

/// A program writes its output to a file in blocks, which its errors, written at once, fall between, as attempt keeps
/// both in the order written: SwiftPM's warning once stood in the middle of Swift Testing's last line, and a run of 403
/// passed tests was refused.
@Test func aRunsLastLineIsReadThoughLinesOfErrorsWereWrittenInItsMiddle() throws {
  let (end, text) = try attemptInOneLog([
    "sh", "-c",
    "printf '✔ Test run with 1 test in 0 suites'; echo 'warning: deprecated, see the build system.' >&2; "
      + "echo 'warning: a second' >&2; printf ' passed after 0.1 seconds.\\n'",
  ])
  #expect(end == .exited(0))
  #expect(swiftTestsPassed(text, counts: [1]), "\(text)")
  try refuseSwiftTestsOtherThan(["ATests": 1], end: end, output: text, listed: [])
}

/// Cut at any point after its first sign, as a block ends where it ends.
@Test(arguments: [1, 2, 7, 20, 38, 45, 60])
func aRunsLastLineCutAnywhereIsReadWhole(at cut: Int) {
  func cutting(_ line: String) -> String {
    """
    ✔ Test a() passed after 0.001 seconds.
    \(line.prefix(cut))warning: '--build-system native' has been deprecated.
    \(line.dropFirst(cut))
    """
  }
  let failed = cutting(
    "✘ Test run with 12 tests in 3 suites failed after 4.5 seconds with 2 issues.")
  #expect(!swiftTestsPassed(failed, counts: [12]))
  let refused = #expect(throws: Refused.self) {
    try refuseSwiftTestsOtherThan(["ATests": 12], end: .exited(0), output: failed, listed: [])
  }
  #expect(
    refused.map { "\($0)".contains("swift test ended with exit status 0 and a run failed") } == true
  )
  let passed = cutting("✔ Test run with 12 tests in 3 suites passed after 4.5 seconds.")
  #expect(swiftTestsPassed(passed, counts: [12]), "\(passed)")
}
