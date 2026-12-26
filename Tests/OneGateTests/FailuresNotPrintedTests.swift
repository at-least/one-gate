import Foundation
import OneGateFixtures
import Testing

@testable import OneGateSteps

/// What Xcode 27.2 wrote of one run, but for its times and folders: the record of its tests, and what xcodebuild printed
/// where they ran in worker processes (`parallelizable` YES) and where they ran in one (NO).
private let record = #"""
  {"testNodes": [{"name": "Test Scheme Action", "nodeType": "Test Plan", "result": "Failed", "children": [
    {"name": "T", "nodeType": "Unit test bundle", "result": "Failed", "children": [
      {"name": "Old", "nodeType": "Test Suite", "result": "Failed", "children": [
        {"name": "testOld()", "nodeIdentifier": "Old/testOld()", "nodeType": "Test Case", "result": "Failed", "children": [
          {"name": "XCTAssertEqual failed: (\"1\") is not equal to (\"2\") - old", "nodeType": "Failure Message"}]}]},
      {"name": "Kites", "nodeType": "Test Suite", "result": "Failed", "children": [
        {"name": "flies()", "nodeIdentifier": "Kites/flies()", "nodeType": "Test Case", "result": "Failed", "children": [
          {"name": "Expectation failed: 1 + 1 == 3\n1 + 1 → 2: the kite is\nno bird", "nodeType": "Failure Message"}]},
        {"name": "passes()", "nodeIdentifier": "Kites/passes()", "nodeType": "Test Case", "result": "Passed"},
        {"name": "exits()", "nodeIdentifier": "Kites/exits()", "nodeType": "Test Case", "result": "Failed", "children": [
          {"name": "A system failure occurred: Error Domain=com.apple.XCTestErrorDomain Code=109 \"Exit tests are not supported when the test host is sandboxed.\" UserInfo={NSLocalizedDescription=Exit tests are not supported when the test host is sandboxed.}", "nodeType": "Failure Message"},
          {"name": "Expectation failed: expected exit status \".failure\", but \".exitCode(EXIT_SUCCESS)\" was reported instead: .failure\nEXIT_SUCCESS → 0", "nodeType": "Failure Message"}]},
        {"name": "lands(n:)", "nodeIdentifier": "Kites/lands(n:)", "nodeType": "Test Case", "result": "Failed", "children": [
          {"name": "1", "nodeType": "Arguments", "result": "Passed"},
          {"name": "2", "nodeType": "Arguments", "result": "Failed", "children": [
            {"name": "Expectation failed: n == 1\nn → 2", "nodeType": "Failure Message"}]}]}]}]}]}]}
  """#

private let printedOfWorkers = """
  Failing tests:
  \tOld.testOld()
  \tKites.flies()
  \t-[Kites lands(n:)]
  \tKites.exits()

  ** TEST EXECUTE FAILED **

  Testing started
  Test suite 'Old' started on 'My Mac - xctest (57280)'
  Test case 'Kites/passes()' passed on 'My Mac - xctest (57288)' (0.000 seconds)
  Test case 'Old.testOld()' failed on 'My Mac - xctest (57280)' (0.671 seconds)
  Test case 'Kites/lands(n:)' failed on 'My Mac - xctest (57288)' (0.001 seconds)
  Test case 'Kites/flies()' failed on 'My Mac - xctest (57288)' (0.001 seconds)
  Test case 'Kites/exits()' failed on 'My Mac - xctest (57288)' (0.001 seconds)
  """

private let printedOfOneProcess = """
  T/a.swift:13: error: -[T.Old testOld] : XCTAssertEqual failed: ("1") is not equal to ("2") - old
  ✘ Test flies() recorded an issue at a.swift:6:24: Expectation failed: 1 + 1 == 3
  ↳ the kite is
    no bird
  ↳ 1 + 1 == 3 → false
  ↳   1 + 1 → 2
  ✘ Test lands(n:) recorded an issue with 1 argument n → 2 at a.swift:7:49: Expectation failed: n == 1
  ↳ n == 1 → false
  ↳   n → 2
  ✘ Test exits() recorded an issue at a.swift:10:36: A system failure occurred
  ↳ Error Domain=com.apple.XCTestErrorDomain Code=109 "Exit tests are not supported when the test host is sandboxed." UserInfo={NSLocalizedDescription=Exit tests are not supported when the test host is sandboxed.}
  ✘ Test exits() recorded an issue at a.swift:10:36: Expectation failed: expected exit status ".failure", but ".exitCode(EXIT_SUCCESS)" was reported instead
  ↳ .failure → .exitCode(EXIT_SUCCESS)
  ↳   EXIT_SUCCESS → 0
  """

@Test func theRecordsWordsOfAFailureAreToldWhereNoneWerePrinted() throws {
  let ran = try xcodeTestsRan(Data(record.utf8))
  let told = ran.failuresNotPrinted(in: printedOfWorkers)
  let noExitTest =
    #"Error Domain=com.apple.XCTestErrorDomain Code=109 "Exit tests are not supported when the test host is sandboxed." "#
    + "UserInfo={NSLocalizedDescription=Exit tests are not supported when the test host is sandboxed.}"
  #expect(
    told == """
      ✘ Test T/Kites/exits() recorded an issue: A system failure occurred: \(noExitTest)
      ✘ Test T/Kites/exits() recorded an issue: Expectation failed: expected exit status ".failure", but ".exitCode(EXIT_SUCCESS)" was reported instead: .failure
      EXIT_SUCCESS → 0
      ✘ Test T/Kites/flies() recorded an issue: Expectation failed: 1 + 1 == 3
      1 + 1 → 2: the kite is
      no bird
      ✘ Test T/Kites/lands(n:) recorded an issue: Expectation failed: n == 1
      n → 2
      ✘ Test T/Old/testOld() recorded an issue: XCTAssertEqual failed: ("1") is not equal to ("2") - old
      """)
  // each word of each is there already, though laid out otherwise
  #expect(ran.failuresNotPrinted(in: printedOfOneProcess) == "")
}

/// A run of a target in one process beside one in workers prints the words of the first alone.
@Test func aFailureThatWasPrintedIsNotToldAgainBesideOneThatWasNot() {
  let ran = XcodeTestsRan(
    ends: ["T/a()": "Failed", "U/b()": "Failed", "U/c()": "Passed"],
    failures: ["T/a()": ["Expectation failed: a == 1"], "U/b()": ["Expectation failed: b == 1"]])
  let printed = "✘ Test a() recorded an issue at a.swift:6:24: Expectation failed: a == 1\n"
  #expect(
    ran.failuresNotPrinted(in: printed)
      == "✘ Test U/b() recorded an issue: Expectation failed: b == 1")
}

/// One test's words, printed once, say nothing of another that failed by the same and of which nothing was printed: which of
/// the two was printed is not asked, so both are told.
@Test func aTextPrintedLessOftenThanItWasRecordedIsToldOfEachTestThatFailedByIt() {
  let same = "Expectation failed: a == 1"
  let ran = XcodeTestsRan(
    ends: ["T/a()": "Failed", "U/a()": "Failed", "U/b()": "Failed"],
    failures: ["T/a()": [same], "U/a()": [same, same], "U/b()": ["Expectation failed: b == 1"]])
  // the words stand twice in what is printed of one failure
  func printed(_ name: String) -> String {
    "✘ Test \(name)() recorded an issue at a.swift:6:24: Expectation failed: \(name) == 1\n↳ \(name) == 1 → false\n"
  }
  let bothTests = """
    ✘ Test T/a() recorded an issue: Expectation failed: a == 1
    ✘ Test U/a() recorded an issue: Expectation failed: a == 1
    """
  #expect(ran.failuresNotPrinted(in: printed("a") + printed("b")) == bothTests)
  #expect(ran.failuresNotPrinted(in: printed("a") + printed("b") + printed("a")) == bothTests)
  #expect(
    ran.failuresNotPrinted(in: printed("a") + printed("b") + printed("a") + printed("a")) == "")
}

/// An issue printed with a comment holds the words of the same failure without one, and is not taken for that too.
@Test func aFailurePrintedWithACommentIsNotTakenForOneWithout() {
  let ran = XcodeTestsRan(
    ends: ["T/a()": "Failed", "U/b()": "Failed"],
    failures: [
      "T/a()": ["Expectation failed: a == 1: the kite"], "U/b()": ["Expectation failed: a == 1"],
    ])
  let printed =
    "✘ Test a() recorded an issue at a.swift:6:24: Expectation failed: a == 1\n↳ the kite\n"
  #expect(
    ran.failuresNotPrinted(in: printed)
      == "✘ Test U/b() recorded an issue: Expectation failed: a == 1")
}

/// XCTest's lines have no mark of Swift Testing's.
@Test func eachFailureThatXCTestPrintsIsCountedByItself() {
  let same = "XCTAssertTrue failed - the kite"
  let ran = XcodeTestsRan(
    ends: ["T/K/testA()": "Failed", "T/K/testB()": "Failed"],
    failures: ["T/K/testA()": [same], "T/K/testB()": [same]])
  let printed = ["testA", "testB"].map { "T/a.swift:13: error: -[T.K \($0)] : \(same)\n" }
  #expect(ran.failuresNotPrinted(in: printed.joined()) == "")
  #expect(ran.failuresNotPrinted(in: printed[0]).split(separator: "\n").count == 2)
}

/// What this program says of a failure with no text is no word that xcodebuild could have printed, so it is not told as one
/// the record holds.
@Test func aFailureThatTheRecordHasNoTextOfIsNotToldAsItsWords() throws {
  let noText = #"""
    {"testNodes": [{"name": "T", "nodeType": "Unit test bundle", "children": [
      {"name": "flies()", "nodeIdentifier": "flies()", "nodeType": "Test Case", "result": "Failed"}]}]}
    """#
  let ran = try xcodeTestsRan(Data(noText.utf8))
  #expect(ran.failures.values.flatMap(\.self).count == 1)
  #expect(ran.failuresNotPrinted(in: "") == "")
}

/// A thousand tests that fail by one text of many lines each are told in the bound that printed ones have.
@Test func theRecordsWordsAreBoundAsPrintedOnesAre() {
  let long = (1...300).map { "line \($0)" }.joined(separator: "\n")
  let names = (1...1000).map { "T/a\($0)()" }
  let ran = XcodeTestsRan(
    ends: Dictionary(uniqueKeysWithValues: names.map { ($0, "Failed") }),
    failures: Dictionary(uniqueKeysWithValues: names.map { ($0, [long]) }))
  let told = why(ran.failuresNotPrinted(in: ""), of: "lines of the record")
  let lines = told.split(separator: "\n")
  #expect(lines.count == 1 + 80 * (1 + issueLinesKept) + 10, "\(lines.count)")
  let left = 300_000 - (lines.count - 1)
  #expect(
    lines.first
      == "(\(left) of the 300000 lines of the record are left out, 920 of them marked as a failure's)"
  )
}

// MARK: an exit test in a sandbox

private func ran(failing texts: [String: [String]]) -> XcodeTestsRan {
  XcodeTestsRan(ends: texts.mapValues { _ in "Failed" }, failures: texts)
}

private let notRun = [
  #"A system failure occurred: Error Domain=com.apple.XCTestErrorDomain Code=109 "Exit tests are not supported when the test host is sandboxed.""#,
  #"Expectation failed: expected exit status ".failure", but ".exitCode(EXIT_SUCCESS)" was reported instead"#,
]

@Test(
  arguments: [
    (
      true,
      "OneGate itself runs in one here, which xcodebuild and the tests it starts are then in too: outside a sandbox the test holds"
    ),
    (
      false,
      "OneGate runs in none, so the tests' host is an app with the App Sandbox (com.apple.security.app-sandbox"
    ),
    (
      nil,
      "either OneGate itself runs in one, which macOS did not answer, or the tests' host is an app with the App Sandbox"
    ),
  ] as [(Bool?, String)])
func anExitTestThatWasNotRunIsToldByWhoseSandboxItWas(isInASandbox: Bool?, whose: String) throws {
  let ran = ran(failing: ["T/exits()": notRun, "T/other()": ["Expectation failed: 1 == 2"]])
  let said = try #require(ran.exitTestsNotRun(isInASandbox: isInASandbox))
  #expect(said.hasPrefix("T/exits() failed as xcodebuild runs no exit test "), "\(said)")
  #expect(said.contains(whose), "\(said)")
  #expect(said.contains("Write the test in a target that swift test runs, "), "\(said)")
  #expect(said.hasSuffix("once in the tests \(isInASandboxWritten)"), "\(said)")
}

/// Where nothing else failed nothing else is to be mended: an exit test that ran and failed is another failure.
@Test func aRunIsToldWhetherItFailedForExitTestsNotRunAlone() {
  #expect(ran(failing: ["T/exits()": notRun]).failedForExitTestsNotRunAlone)
  #expect(!ran(failing: ["T/exits()": [notRun[1]]]).failedForExitTestsNotRunAlone)
  #expect(ran(failing: ["T/exits()": [notRun[1]]]).exitTestsNotRun(isInASandbox: true) == nil)
  #expect(!ran(failing: ["T/exits()": notRun + ["other"]]).failedForExitTestsNotRunAlone)
  #expect(!ran(failing: ["T/exits()": notRun, "T/b()": []]).failedForExitTestsNotRunAlone)
  #expect(!XcodeTestsRan().failedForExitTestsNotRunAlone)
}

#if os(macOS)
  /// macOS starts no sandbox within another, by which the answer is held where these tests run in one; and where they do
  /// not, one is started here. A test asks by the text that the refusal gives, as a trait does: from no actor, in a target whose own is
  /// the main one.
  @Test func whetherAProcessRunsInASandboxIsAsMacOSHasIt() throws {
    try inFolder { folder in
      try write(
        [
          "main.swift":
            "import Foundation\n\(isInASandboxWritten)\nnonisolated func asked() -> Bool { isInASandbox() }\nprint(asked())\n"
        ],
        in: folder)
      try buildByTheStandard(options: ["-default-isolation", "MainActor"], in: folder)
      let direct = try answer(["\(folder)/main"])
      let (end, said) = try attemptInOneLog(
        ["sandbox-exec", "-p", "(version 1)(allow default)", "\(folder)/main"])
      let isWithinOne = said.contains("sandbox_apply: Operation not permitted")
      #expect(isInASandbox() == isWithinOne)
      #expect(direct == "\(isWithinOne)")
      if !isWithinOne { #expect(said == "true", "ended with \(end)") }
    }
  }
#else
  @Test func noProcessOfASystemWithoutThemIsInASandboxOfMacOSs() {
    #expect(isInASandbox() == false)
  }
#endif
